#!/usr/bin/env python3
"""Exercise the actual native bootstrap without credentials, network or PowerPoint."""
import argparse
import json
import os
from pathlib import Path
import shlex
import signal
import subprocess
import sys
import tempfile
import time

parser = argparse.ArgumentParser()
parser.add_argument("--app", default=str(Path(__file__).resolve().parents[1] / ".build/debug/OfficeCursor"))
args = parser.parse_args()
app = str(Path(args.app).resolve())

with tempfile.TemporaryDirectory(prefix="ppt-bootstrap-") as temporary:
    root = Path(temporary)
    healthy = root / "working path"
    healthy.mkdir()
    (healthy / "python3").symlink_to(sys.executable)
    slow = root / "slow"
    slow.mkdir()
    pidfile = root / "probe.pid"
    # Ignore SIGTERM to require the resolver's hard timeout; exec keeps one PID.
    probe = "import os,signal,time; open(os.environ['PROBE_PID_FILE'],'w').write(str(os.getpid())); signal.signal(signal.SIGTERM,signal.SIG_IGN); time.sleep(30)"
    (slow / "python3").write_text("#!/bin/sh\nexec " + shlex.quote(sys.executable) + " -c " + shlex.quote(probe) + "\n")
    (slow / "python3").chmod(0o700)
    fixture = root / "worker 空格.py"
    fixture.write_text("import json,os,sys; print(json.dumps({'args':sys.argv[1:],'stdin':sys.stdin.read(),'pid':os.getpid(),'group':os.getpgrp()}))")
    requested = ["session", "deck with 空格.pptx", "--instruction-file", "request with spaces.json", "--named-reference", "image.png", "a name", "--api-stdin"]
    environment = dict(os.environ, PATH=str(slow) + os.pathsep + str(healthy), PROBE_PID_FILE=str(pidfile))
    started = time.monotonic()
    with subprocess.Popen([app, "--launch-native-worker", str(fixture), *requested], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=environment) as launched:
        stdout, stderr = launched.communicate("fake-test-settings", timeout=10)
        bootstrap_pid = launched.pid
        assert launched.returncode == 0, stderr
    lines = stdout.splitlines()
    assert lines[:2] == ["PPT_CURSOR_PHASE=检查环境", "PPT_CURSOR_PHASE=读取"], lines
    output = json.loads(lines[-1])
    assert output['args'] == requested and output['stdin'] == 'fake-test-settings', output
    assert output['pid'] == output['group'] == bootstrap_pid, output
    assert 2 <= time.monotonic() - started < 8
    def alive(pid):
        try: os.kill(pid, 0); return True
        except ProcessLookupError: return False
    assert not alive(int(pidfile.read_text())), "Timed-out Python survived"

    # With no usable interpreter, fail as an environment problem, not API auth.
    result = subprocess.run([app, "--launch-native-worker", str(fixture)], input="fake-test-settings", text=True, capture_output=True, env=dict(environment, PATH=str(root / 'missing')), timeout=3)
    assert result.returncode == 5 and '找不到装有 Pillow' in result.stderr
    assert 'fake-test-settings' not in result.stdout + result.stderr

    # Every candidate hangs: the total budget stops searching and reports recovery.
    blocked = []
    for index in range(5):
        directory = root / ('blocked-' + str(index))
        directory.mkdir()
        (directory / 'python3').write_bytes((slow / 'python3').read_bytes())
        (directory / 'python3').chmod(0o700)
        blocked.append(str(directory))
    started = time.monotonic()
    result = subprocess.run([app, "--launch-native-worker", str(fixture)], text=True, capture_output=True,
                            env=dict(environment, PATH=os.pathsep.join(blocked)), timeout=12)
    assert result.returncode == 5 and '超时' in result.stderr
    assert 7.8 <= time.monotonic() - started < 11
    assert not alive(int(pidfile.read_text()))

    # A pre-existing stop request must prevent worker execution after the probe.
    control = root / "control"
    control.mkdir()
    (control / "stop").touch()
    result = subprocess.run([app, "--launch-native-worker", str(fixture)], input="fake-test-settings", text=True, capture_output=True, env=dict(environment, PATH=str(healthy), PPT_CURSOR_CONTROL_DIRECTORY=str(control)), timeout=3)
    assert result.returncode == 0 and 'PPT_CURSOR_PHASE=读取' not in result.stdout

    # Stop during a blocked probe; no probe may be left running.
    pidfile.unlink()
    process = subprocess.Popen([app, "--launch-native-worker", str(fixture)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=environment)
    try:
        deadline = time.monotonic() + 4
        while (not pidfile.exists() or not pidfile.read_text().strip()) and time.monotonic() < deadline: time.sleep(.01)
        assert pidfile.exists() and pidfile.read_text().strip(), "Probe did not start"
        probe_pid = int(pidfile.read_text())
        os.killpg(process.pid, signal.SIGTERM)
        process.communicate(timeout=3)
        deadline = time.monotonic() + 3
        while alive(probe_pid) and time.monotonic() < deadline: time.sleep(.01)
        assert not alive(probe_pid), "Cancelled bootstrap left a probe running"
    finally:
        if process.poll() is None: process.kill(); process.wait()
        if pidfile.exists() and alive(int(pidfile.read_text())): os.kill(int(pidfile.read_text()), signal.SIGKILL)
print("Native bootstrap timeout/fallback, argument and stdin preservation, failure classification and stop passed")
