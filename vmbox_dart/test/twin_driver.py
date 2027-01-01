"""Runs pure functions of the shell twin: a JSON line in, a JSON line out."""

import json
import sys
from datetime import UTC, datetime

sys.path.insert(0, sys.argv[1])

import last_event
import rtc_alarm
import serial_exec

for line in sys.stdin:
    what, value = json.loads(line)
    if what == "alarm":
        now, regs, power = value
        report = rtc_alarm.build_report(
            datetime.fromtimestamp(now, tz=UTC), regs, power
        ).as_dict()
        answer = [report[key] for key in ("aie", "rtc_en", "armed", "alarm_epoch")]
    elif what == "stop":
        answer = last_event.classify(value)
    else:
        answer = serial_exec.clean(bytes(value))
    print(json.dumps(answer), flush=True)
