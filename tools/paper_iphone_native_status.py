#!/usr/bin/env python3
"""Strict actual single-method Apple XCTest pipeline evidence.

Xcode test-without-building can emit TEST EXECUTE SUCCEEDED; ordinary
xcodebuild test can emit TEST SUCCEEDED. Neither marker replaces the actual
pipefail runner status, native XCTest case result or original scope proof.
"""
from pathlib import Path
import re
import sys

SUCCESS={"** TEST SUCCEEDED **","** TEST EXECUTE SUCCEEDED **"}
FAILURE=re.compile(r"^\*\* (?:TEST(?: EXECUTE| BUILD)?|BUILD) FAILED \*\*$")
CASE=re.compile(r"^Test Case '-\[[^\]\r\n]+\]' (passed|failed|skipped) \([0-9]+(?:\.[0-9]+)? seconds\)\.$")
SUMMARY=re.compile(r"^Executed (\d+) tests?, with (\d+) failures? \((\d+) unexpected\)(?: in .*)?$")


def native_log_success(text: str) -> bool:
    lines=[line.strip() for line in text.splitlines()]
    if sum(line in SUCCESS for line in lines)!=1 or any(FAILURE.fullmatch(line) for line in lines):
        return False
    cases=[match.group(1) for line in lines if (match:=CASE.fullmatch(line))]
    summaries=[tuple(map(int,match.groups())) for line in lines if (match:=SUMMARY.fullmatch(line))]
    return (cases==["passed"] and bool(summaries) and all(count==(1,0,0) for count in summaries)
            and not any(line=="Failing tests:" or (line.startswith("Test Suite ") and " failed" in line) for line in lines))


def raw_regular(path: Path) -> bool:
    return path.is_file() and not path.is_symlink()


def native_iphone_pipeline_pass(folder: Path) -> bool:
    # The shell captures the actual pipefail pipeline exit immediately after
    # xcodebuild | tee, before any marker or durable-observer checks.
    status=folder/"xcodebuild-pipeline-status.txt";log=folder/"test.log"
    return (raw_regular(status) and status.read_text().strip()=="0" and raw_regular(log)
            and native_log_success(log.read_text(errors="replace")))


def native_iphone_pass(folder: Path) -> bool:
    status=folder/"status.txt"
    return (raw_regular(status) and status.read_text().strip()=="0" and native_iphone_pipeline_pass(folder))


if __name__=="__main__":
    if len(sys.argv)!=2:raise SystemExit(2)
    raise SystemExit(0 if native_iphone_pipeline_pass(Path(sys.argv[1])) else 1)
