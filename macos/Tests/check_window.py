"""Collect a short main-thread sample only if our UI test stalls on a CI machine."""
from pathlib import Path
import subprocess, sys, os

exe = Path(__file__).resolve().parent.parent / 'build' / 'check-window'
with subprocess.Popen([str(exe)]) as process:
    try:
        code = process.wait(timeout=20)
    except subprocess.TimeoutExpired:
        if os.environ.get('GITHUB_ACTIONS') == 'true':
            sample = exe.with_suffix('.sample')
            try:
                subprocess.run(['/usr/bin/sample', str(process.pid), '1', '8', '-file', str(sample)], timeout=10, check=True)
                block = sample.read_text('utf8', errors='replace').split('Call graph:')[-1]
                main = block.split('Thread_')
                rows = main[1].splitlines() if len(main) > 1 else block.splitlines()
                print('Main thread of check-window after 20 seconds', flush=True)
                for line in rows[-55:]:
                    print(" ".join(line.split())[:200], flush=True)
            except (OSError, subprocess.SubprocessError) as error:
                print(type(error).__name__)
        try:
            code = process.wait(timeout=45)
        except subprocess.TimeoutExpired:
            process.terminate()
            code = 3
sys.exit(code)
