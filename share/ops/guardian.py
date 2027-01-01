"""Altare website watchdog supervisor. Never start or signal VHTTPD directly."""
import fcntl
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import subprocess
import sys
import time

ops = Path(__file__).resolve().parent
args = sys.argv[1:]
if args not in ([], ['probe']):
    raise SystemExit('usage: guardian.py [probe]')
state = ops / 'probe' if args else ops
os.umask(0o077)


def acquire(handle):
    try:
        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return True
    except BlockingIOError:
        return False


def supervise():
    delay = 1
    observing = False
    while True:
        try:
            if (state / 'maintenance').exists():
                delay = 1
                time.sleep(.5)
                continue
            # Existing deployments may have a watcher outside this process tree.
            # Release the test lock before spawning. watch.py arbitrates any race.
            with (state / 'watch.lock').open('a+') as lock:
                running = not acquire(lock)
            if running:
                if not observing:
                    logging.info('existing watch lock held')
                observing = True
                delay = 1
                time.sleep(.5)
                continue
            observing = False
            started = time.monotonic()
            child = subprocess.Popen([sys.executable, str(ops / 'watch.py'), *args],
                                     stdin=subprocess.DEVNULL, start_new_session=True)
            logging.info('started watch %s', child.pid)
            status = child.wait()
            logging.warning('watch exited %s status %s', child.pid, status)
            if time.monotonic() - started >= 30:
                delay = 1
                continue
        except Exception:
            logging.exception('watch supervision failed')
        time.sleep(delay)
        delay = min(30, delay * 2)


if __name__ == '__main__':
    with (state / 'guardian.lock').open('a+') as singleton:
        if acquire(singleton):
            logging.basicConfig(level=logging.INFO, format='%(asctime)s %(message)s',
                                handlers=[RotatingFileHandler(state / 'guardian.log',
                                                              maxBytes=262144, backupCount=2)])
            (state / 'guardian.pid').write_text(str(os.getpid()))
            supervise()
