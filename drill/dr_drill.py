#!/usr/bin/env python3
"""Failover drill for the warm standby.

Commands:
  status     Read-only. Shows the replica, its lag, the standby group and the DNS lever.
  failover   Checks, then (with --execute) promotes the DR replica, grows the standby
             group and optionally forces DNS to the standby. Prints how long each step took.
  reset-dns  Takes the DNS lever back, so traffic follows the primary health check again.

Without --execute, failover only runs the checks and prints the plan.

Promoting the replica cannot be undone. The old primary stops being the source of truth.
See docs/runbook.md before you run it against a system that matters.
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from collections.abc import Callable
from dataclasses import asdict, dataclass, field
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

LAG_WINDOW = timedelta(minutes=10)


class DrillError(Exception):
    """A check failed or a step did not finish. Nothing further was changed."""


@dataclass(frozen=True)
class Config:
    primary_region: str
    dr_region: str
    dr_db_identifier: str
    dr_asg_name: str
    health_check_id: str
    rpo_seconds: int
    target_capacity: int
    backup_retention: int
    wait_timeout_s: int = 1800

    @classmethod
    def load(cls, path: Path) -> Config:
        raw = json.loads(path.read_text())
        known = set(cls.__dataclass_fields__)
        return cls(**{k: v for k, v in raw.items() if k in known})


@dataclass
class Status:
    db_status: str
    is_replica: bool
    lag_seconds: float | None
    within_rpo: bool
    asg_desired: int
    asg_in_service: int
    dns_forced: bool


@dataclass
class Step:
    name: str
    seconds: float
    detail: str = ""


@dataclass
class Report:
    executed: bool
    steps: list[Step] = field(default_factory=list)
    total_seconds: float = 0.0


class Drill:
    def __init__(
        self,
        cfg: Config,
        rds: Any,
        cloudwatch: Any,
        autoscaling: Any,
        route53: Any,
        clock: Callable[[], float] = time.monotonic,
        sleep: Callable[[float], None] = time.sleep,
        now: Callable[[], datetime] = lambda: datetime.now(UTC),
    ) -> None:
        self.cfg = cfg
        self.rds = rds
        self.cloudwatch = cloudwatch
        self.autoscaling = autoscaling
        self.route53 = route53
        self.clock = clock
        self.sleep = sleep
        self.now = now

    # --- reads -------------------------------------------------------------------

    def _replica(self) -> dict[str, Any]:
        found = self.rds.describe_db_instances(DBInstanceIdentifier=self.cfg.dr_db_identifier)["DBInstances"]
        if not found:
            raise DrillError(f"DB instance {self.cfg.dr_db_identifier} not found in {self.cfg.dr_region}")
        replica: dict[str, Any] = found[0]
        return replica

    def _lag_seconds(self) -> float | None:
        end = self.now()
        points = self.cloudwatch.get_metric_statistics(
            Namespace="AWS/RDS",
            MetricName="ReplicaLag",
            Dimensions=[{"Name": "DBInstanceIdentifier", "Value": self.cfg.dr_db_identifier}],
            StartTime=end - LAG_WINDOW,
            EndTime=end,
            Period=60,
            Statistics=["Maximum"],
        )["Datapoints"]
        if not points:
            return None
        newest = max(points, key=lambda p: p["Timestamp"])
        return float(newest["Maximum"])

    def _asg(self) -> dict[str, Any]:
        groups = self.autoscaling.describe_auto_scaling_groups(AutoScalingGroupNames=[self.cfg.dr_asg_name])["AutoScalingGroups"]
        if not groups:
            raise DrillError(f"Auto Scaling group {self.cfg.dr_asg_name} not found in {self.cfg.dr_region}")
        group: dict[str, Any] = groups[0]
        return group

    @staticmethod
    def _in_service(group: dict[str, Any]) -> int:
        return sum(1 for i in group["Instances"] if i["LifecycleState"] == "InService" and i["HealthStatus"] == "Healthy")

    def status(self) -> Status:
        db = self._replica()
        lag = self._lag_seconds()
        group = self._asg()
        check = self.route53.get_health_check(HealthCheckId=self.cfg.health_check_id)["HealthCheck"]
        return Status(
            db_status=db["DBInstanceStatus"],
            is_replica="ReadReplicaSourceDBInstanceIdentifier" in db,
            lag_seconds=lag,
            within_rpo=lag is not None and lag <= self.cfg.rpo_seconds,
            asg_desired=group["DesiredCapacity"],
            asg_in_service=self._in_service(group),
            dns_forced=bool(check["HealthCheckConfig"].get("Inverted", False)),
        )

    # --- checks ------------------------------------------------------------------

    def preflight(self, accept_data_loss: bool) -> Status:
        st = self.status()
        if not st.is_replica:
            raise DrillError("The DR instance is not a replica: it was already promoted, or it never replicated.")
        if st.db_status != "available":
            raise DrillError(f"The replica is {st.db_status!r}, not 'available'.")
        if not st.within_rpo and not accept_data_loss:
            shown = "no data" if st.lag_seconds is None else f"{st.lag_seconds:.0f} s"
            raise DrillError(f"Replica lag is {shown}; the RPO is {self.cfg.rpo_seconds} s. Pass --accept-data-loss to promote anyway.")
        group = self._asg()
        if group["MaxSize"] < self.cfg.target_capacity:
            raise DrillError(f"The standby group allows {group['MaxSize']} instances, the target is {self.cfg.target_capacity}.")
        return st

    # --- steps -------------------------------------------------------------------

    def _wait(self, what: str, done: Callable[[], bool]) -> None:
        deadline = self.clock() + self.cfg.wait_timeout_s
        while not done():
            if self.clock() >= deadline:
                raise DrillError(f"Timed out after {self.cfg.wait_timeout_s} s waiting for {what}.")
            self.sleep(15)

    def _promote(self) -> str:
        self.rds.promote_read_replica(
            DBInstanceIdentifier=self.cfg.dr_db_identifier,
            BackupRetentionPeriod=self.cfg.backup_retention,
        )

        def promoted() -> bool:
            db = self._replica()
            return db["DBInstanceStatus"] == "available" and "ReadReplicaSourceDBInstanceIdentifier" not in db

        self._wait("the replica to become a standalone instance", promoted)
        return f"{self.cfg.dr_db_identifier} is writable, backup retention {self.cfg.backup_retention} days"

    def _scale(self) -> str:
        self.autoscaling.set_desired_capacity(
            AutoScalingGroupName=self.cfg.dr_asg_name,
            DesiredCapacity=self.cfg.target_capacity,
            HonorCooldown=False,
        )
        self._wait(
            f"{self.cfg.target_capacity} healthy instances",
            lambda: self._in_service(self._asg()) >= self.cfg.target_capacity,
        )
        return f"{self.cfg.target_capacity} instances in service"

    def _force_dns(self) -> str:
        self.route53.update_health_check(HealthCheckId=self.cfg.health_check_id, Inverted=True)
        return "primary health check inverted: Route 53 answers with the standby"

    def failover(self, execute: bool, accept_data_loss: bool = False, force_dns: bool = False) -> Report:
        st = self.preflight(accept_data_loss)
        report = Report(executed=execute)
        lag = "no data" if st.lag_seconds is None else f"{st.lag_seconds:.0f} s"
        plan: list[tuple[str, Callable[[], str]]] = [
            ("promote the replica", self._promote),
            ("grow the standby group", self._scale),
        ]
        if force_dns:
            plan.append(("force DNS to the standby", self._force_dns))

        start = self.clock()
        report.steps.append(Step("checks", 0.0, f"replica available, lag {lag}, RPO {self.cfg.rpo_seconds} s"))
        for name, action in plan:
            if not execute:
                report.steps.append(Step(name, 0.0, "dry run, not executed"))
                continue
            began = self.clock()
            detail = action()
            report.steps.append(Step(name, round(self.clock() - began, 1), detail))
        if not force_dns:
            report.steps.append(Step("DNS", 0.0, "follows the primary health check; pass --force-dns to move it during a drill"))
        report.total_seconds = round(self.clock() - start, 1)
        return report

    def reset_dns(self) -> str:
        self.route53.update_health_check(HealthCheckId=self.cfg.health_check_id, Inverted=False)
        return "primary health check back to normal"


def _clients(cfg: Config) -> tuple[Any, Any, Any, Any]:
    import boto3  # imported here so the tests need no AWS libraries

    return (
        boto3.client("rds", region_name=cfg.dr_region),
        boto3.client("cloudwatch", region_name=cfg.dr_region),
        boto3.client("autoscaling", region_name=cfg.dr_region),
        boto3.client("route53"),
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--config", type=Path, default=Path("drill.json"), help="output of: terraform output -json drill_config")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("status")
    fail = sub.add_parser("failover")
    fail.add_argument("--execute", action="store_true", help="really promote and scale; without it only the checks run")
    fail.add_argument("--accept-data-loss", action="store_true", help="promote even if the lag is above the RPO or unknown")
    fail.add_argument("--force-dns", action="store_true", help="also invert the primary health check")
    sub.add_parser("reset-dns")
    args = parser.parse_args(argv)

    cfg = Config.load(args.config)
    rds, cloudwatch, autoscaling, route53 = _clients(cfg)
    drill = Drill(cfg, rds, cloudwatch, autoscaling, route53)
    try:
        if args.command == "status":
            st = drill.status()
            print(json.dumps(asdict(st), indent=2))
            return 0 if st.is_replica and st.within_rpo else 1
        if args.command == "failover":
            report = drill.failover(args.execute, args.accept_data_loss, args.force_dns)
            print(json.dumps(asdict(report), indent=2))
            return 0
        print(drill.reset_dns())
        return 0
    except DrillError as err:
        print(f"drill stopped: {err}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
