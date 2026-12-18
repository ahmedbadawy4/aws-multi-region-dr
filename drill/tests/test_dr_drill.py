import json
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

import pytest

import dr_drill
from dr_drill import Config, Drill, DrillError

NOW = datetime(2026, 12, 1, 12, 0, tzinfo=UTC)


def make_config(**overrides: Any) -> Config:
    values: dict[str, Any] = {
        "primary_region": "eu-west-1",
        "dr_region": "eu-central-1",
        "dr_db_identifier": "dev-shop-dr",
        "dr_asg_name": "dev-shop-dr-standby",
        "health_check_id": "hc-1",
        "rpo_seconds": 300,
        "target_capacity": 2,
        "backup_retention": 7,
        "wait_timeout_s": 120,
    }
    values.update(overrides)
    return Config(**values)


class World:
    """Fake AWS clients that share one call log and one clock."""

    def __init__(
        self,
        *,
        replica: bool = True,
        db_status: str = "available",
        lag: float | None = 20.0,
        asg_max: int = 4,
        promote_polls: int = 2,
        scale_polls: int = 2,
        promote_never_finishes: bool = False,
        health_check_inverted: bool = False,
    ) -> None:
        self.calls: list[str] = []
        self.t = 0.0
        self.replica = replica
        self.db_status = db_status
        self.lag = lag
        self.asg_max = asg_max
        self.promote_polls = promote_polls
        self.scale_polls = scale_polls
        self.promote_never_finishes = promote_never_finishes
        self.inverted = health_check_inverted
        self.promoting = False
        self.desired = 1
        self.scaling = False
        self.rds = _Rds(self)
        self.cloudwatch = _Cloudwatch(self)
        self.autoscaling = _Autoscaling(self)
        self.route53 = _Route53(self)

    def clock(self) -> float:
        return self.t

    def sleep(self, seconds: float) -> None:
        self.t += seconds

    def drill(self, **cfg: Any) -> Drill:
        return Drill(
            make_config(**cfg),
            self.rds,
            self.cloudwatch,
            self.autoscaling,
            self.route53,
            clock=self.clock,
            sleep=self.sleep,
            now=lambda: NOW,
        )

    def mutating(self) -> list[str]:
        return [c for c in self.calls if c.split(":")[0] in {"promote", "scale", "invert", "reset"}]


class _Rds:
    def __init__(self, world: World) -> None:
        self.w = world

    def describe_db_instances(self, DBInstanceIdentifier: str) -> dict[str, Any]:
        w = self.w
        db: dict[str, Any] = {"DBInstanceIdentifier": DBInstanceIdentifier, "DBInstanceStatus": w.db_status}
        if w.promoting:
            if w.promote_never_finishes:
                db["DBInstanceStatus"] = "modifying"
                db["ReadReplicaSourceDBInstanceIdentifier"] = "arn:source"
            elif w.promote_polls > 0:
                w.promote_polls -= 1
                db["DBInstanceStatus"] = "modifying"
                db["ReadReplicaSourceDBInstanceIdentifier"] = "arn:source"
        elif w.replica:
            db["ReadReplicaSourceDBInstanceIdentifier"] = "arn:source"
        return {"DBInstances": [db]}

    def promote_read_replica(self, DBInstanceIdentifier: str, BackupRetentionPeriod: int) -> None:
        self.w.calls.append(f"promote:{DBInstanceIdentifier}:{BackupRetentionPeriod}")
        self.w.promoting = True


class _Cloudwatch:
    def __init__(self, world: World) -> None:
        self.w = world

    def get_metric_statistics(self, **kwargs: Any) -> dict[str, Any]:
        assert kwargs["MetricName"] == "ReplicaLag"
        assert kwargs["Dimensions"] == [{"Name": "DBInstanceIdentifier", "Value": "dev-shop-dr"}]
        if self.w.lag is None:
            return {"Datapoints": []}
        return {
            "Datapoints": [
                {"Timestamp": NOW - timedelta(minutes=5), "Maximum": 9999.0},
                {"Timestamp": NOW - timedelta(minutes=1), "Maximum": self.w.lag},
            ]
        }


class _Autoscaling:
    def __init__(self, world: World) -> None:
        self.w = world

    def describe_auto_scaling_groups(self, AutoScalingGroupNames: list[str]) -> dict[str, Any]:
        w = self.w
        in_service = w.desired
        if w.scaling:
            if w.scale_polls > 0:
                w.scale_polls -= 1
                in_service = 1
        instances = [{"LifecycleState": "InService", "HealthStatus": "Healthy"} for _ in range(in_service)]
        instances.append({"LifecycleState": "Pending", "HealthStatus": "Healthy"})
        return {
            "AutoScalingGroups": [
                {
                    "AutoScalingGroupName": AutoScalingGroupNames[0],
                    "DesiredCapacity": w.desired,
                    "MaxSize": w.asg_max,
                    "Instances": instances,
                }
            ]
        }

    def set_desired_capacity(self, AutoScalingGroupName: str, DesiredCapacity: int, HonorCooldown: bool) -> None:
        assert HonorCooldown is False
        self.w.calls.append(f"scale:{AutoScalingGroupName}:{DesiredCapacity}")
        self.w.desired = DesiredCapacity
        self.w.scaling = True


class _Route53:
    def __init__(self, world: World) -> None:
        self.w = world

    def get_health_check(self, HealthCheckId: str) -> dict[str, Any]:
        return {"HealthCheck": {"Id": HealthCheckId, "HealthCheckConfig": {"Inverted": self.w.inverted}}}

    def update_health_check(self, HealthCheckId: str, Inverted: bool) -> None:
        self.w.calls.append(f"{'invert' if Inverted else 'reset'}:{HealthCheckId}")
        self.w.inverted = Inverted


# --- status -------------------------------------------------------------------------


def test_status_reports_lag_from_the_newest_datapoint() -> None:
    st = World(lag=42.0).drill().status()
    assert st.is_replica and st.db_status == "available"
    assert st.lag_seconds == 42.0
    assert st.within_rpo
    assert st.asg_desired == 1 and st.asg_in_service == 1
    assert not st.dns_forced


def test_status_flags_lag_above_the_rpo() -> None:
    st = World(lag=301.0).drill().status()
    assert not st.within_rpo


def test_status_without_lag_data_is_not_within_the_rpo() -> None:
    st = World(lag=None).drill().status()
    assert st.lag_seconds is None and not st.within_rpo


def test_status_shows_a_forced_dns_lever() -> None:
    assert World(health_check_inverted=True).drill().status().dns_forced


# --- failover checks ----------------------------------------------------------------


def test_dry_run_changes_nothing() -> None:
    w = World()
    report = w.drill().failover(execute=False, force_dns=True)
    assert not report.executed
    assert w.mutating() == []
    names = [s.name for s in report.steps]
    assert names == ["checks", "promote the replica", "grow the standby group", "force DNS to the standby"]
    assert all("dry run" in s.detail for s in report.steps[1:])


def test_refuses_when_lag_is_above_the_rpo() -> None:
    w = World(lag=900.0)
    with pytest.raises(DrillError, match="Replica lag is 900 s"):
        w.drill().failover(execute=True)
    assert w.mutating() == []


def test_refuses_when_there_is_no_lag_data() -> None:
    w = World(lag=None)
    with pytest.raises(DrillError, match="no data"):
        w.drill().failover(execute=True)
    assert w.mutating() == []


def test_accept_data_loss_overrides_the_lag_check() -> None:
    w = World(lag=900.0)
    report = w.drill().failover(execute=True, accept_data_loss=True)
    assert report.executed
    assert any(c.startswith("promote:") for c in w.calls)


def test_refuses_when_the_instance_is_already_promoted() -> None:
    w = World(replica=False)
    with pytest.raises(DrillError, match="not a replica"):
        w.drill().failover(execute=True)
    assert w.mutating() == []


def test_refuses_when_the_replica_is_not_available() -> None:
    w = World(db_status="creating")
    with pytest.raises(DrillError, match="'creating'"):
        w.drill().failover(execute=True)
    assert w.mutating() == []


def test_refuses_when_the_group_cannot_grow_to_the_target() -> None:
    w = World(asg_max=1)
    with pytest.raises(DrillError, match="allows 1 instances"):
        w.drill().failover(execute=True)
    assert w.mutating() == []


# --- failover execution -------------------------------------------------------------


def test_execute_promotes_then_scales_and_leaves_dns_alone() -> None:
    w = World()
    report = w.drill().failover(execute=True)
    assert w.mutating() == ["promote:dev-shop-dr:7", "scale:dev-shop-dr-standby:2"]
    assert report.executed
    assert [s.name for s in report.steps] == ["checks", "promote the replica", "grow the standby group", "DNS"]
    assert "follows the primary health check" in report.steps[-1].detail
    assert report.total_seconds == sum(s.seconds for s in report.steps)


def test_force_dns_comes_last() -> None:
    w = World()
    w.drill().failover(execute=True, force_dns=True)
    assert w.mutating() == ["promote:dev-shop-dr:7", "scale:dev-shop-dr-standby:2", "invert:hc-1"]
    assert w.inverted


def test_step_durations_come_from_the_waits() -> None:
    w = World(promote_polls=2, scale_polls=1)
    report = w.drill().failover(execute=True)
    promote, scale = report.steps[1], report.steps[2]
    assert promote.seconds == 30.0  # two polls of 15 s before the instance is standalone
    assert scale.seconds == 15.0


def test_times_out_when_the_promotion_never_finishes_and_does_not_continue() -> None:
    w = World(promote_never_finishes=True)
    with pytest.raises(DrillError, match="Timed out after 120 s"):
        w.drill().failover(execute=True, force_dns=True)
    assert w.mutating() == ["promote:dev-shop-dr:7"]


def test_reset_dns_clears_the_lever() -> None:
    w = World(health_check_inverted=True)
    assert "back to normal" in w.drill().reset_dns()
    assert w.calls == ["reset:hc-1"]
    assert not w.inverted


# --- config -------------------------------------------------------------------------


def test_config_loads_terraform_output_and_ignores_extra_keys(tmp_path: Path) -> None:
    path = tmp_path / "drill.json"
    path.write_text(
        json.dumps(
            {
                "primary_region": "eu-west-1",
                "dr_region": "eu-central-1",
                "dr_db_identifier": "dev-shop-dr",
                "dr_asg_name": "dev-shop-dr-standby",
                "health_check_id": "hc-1",
                "rpo_seconds": 300,
                "target_capacity": 2,
                "backup_retention": 7,
                "application_health": "https://shop.example.com/healthz",
            }
        )
    )
    cfg = Config.load(path)
    assert cfg.dr_db_identifier == "dev-shop-dr"
    assert cfg.wait_timeout_s == 1800


def test_module_exposes_main() -> None:
    assert callable(dr_drill.main)
