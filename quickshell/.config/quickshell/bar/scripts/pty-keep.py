#!/usr/bin/env python3
"""Garde une commande en vie quand le terminal est fermé en pleine transaction pacman.

usage : pty-keep.py <commande> [arguments…]   (lancé par update-session.sh)

`trap '' HUP` ne suffit pas : sudo envoie lui-même SIGHUP à pacman quand son
terminal disparaît, et pacman arrête alors la transaction après le paquet en
cours. La commande tourne donc dans un pseudo-terminal tenu par ce relais ;
touches (Ctrl+C, mot de passe sudo…) et affichage passent tels quels.
Fenêtre fermée : tant que db.lck existe, le relais tient le terminal et répond
« fin de saisie » aux questions (= non) ; ensuite il le ferme normalement.
Code de sortie : celui de la commande (128 + n si tuée par le signal n).
LUMI_LOG : fichier où copier l'affichage (la fin seulement, jamais la saisie).
LUMI_DB_LCK : chemin remplaçable pour les tests.
"""
import fcntl
import os
import pty
import select
import signal
import sys
import termios
import time
import tty

LOCK = os.environ.get("LUMI_DB_LCK", "/var/lib/pacman/db.lck")



class Log:
    """Copie de l'affichage, pour expliquer un échec (update-why.py)."""
    def __init__(self, path):
        self.fd = None
        try:
            if path:
                self.fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
        except OSError:
            pass

    def add(self, data):
        if self.fd is None:
            return
        try:
            os.write(self.fd, data)
            end = os.lseek(self.fd, 0, os.SEEK_CUR)
            if end > 4 << 20:        # barres de progression : garde la fin
                tail = os.pread(self.fd, 256 << 10, end - (256 << 10))
                os.ftruncate(self.fd, 0)
                os.lseek(self.fd, 0, os.SEEK_SET)
                os.write(self.fd, tail)
        except OSError:
            self.fd = None


def write_all(fd, data):
    while data:
        data = data[os.write(fd, data):]


def main(cmd):
    if not os.isatty(0):
        os.execvp(cmd[0], cmd)
    attrs = termios.tcgetattr(0)

    def size():
        return fcntl.ioctl(0, termios.TIOCGWINSZ, b"\0" * 8)

    winsize = size()
    log = Log(os.environ.get("LUMI_LOG"))
    pid, fd = pty.fork()
    if pid == 0:
        # réglages modifiés par Python, à rendre à la commande
        signal.signal(signal.SIGPIPE, signal.SIG_DFL)
        signal.signal(signal.SIGXFSZ, signal.SIG_DFL)
        termios.tcsetattr(0, termios.TCSANOW, attrs)
        fcntl.ioctl(0, termios.TIOCSWINSZ, winsize)
        try:
            os.execvp(cmd[0], cmd)
        finally:
            os._exit(127)

    signal.signal(signal.SIGHUP, signal.SIG_IGN)

    def resize(*_):
        try:
            fcntl.ioctl(fd, termios.TIOCSWINSZ, size())
        except OSError:
            pass
    signal.signal(signal.SIGWINCH, resize)

    alive = True      # le vrai terminal est encore là
    idle = 0          # tours de suite sans transaction, terminal fermé
    last = 0.0
    status = None
    try:
        tty.setraw(0)
    except (OSError, termios.error):
        alive = False
    try:
        while True:
            ready = select.select([fd, 0] if alive else [fd], [], [], 0 if status is not None else 0.5)[0]
            if fd in ready:
                try:
                    data = os.read(fd, 65536)
                except OSError:
                    data = b""
                if not data:      # plus personne sur le pseudo-terminal
                    break
                log.add(data)
                if alive:
                    try:
                        write_all(1, data)
                    except OSError:
                        alive = False
            elif status is not None:
                break             # commande finie et tout est affiché
            if alive and 0 in ready:
                try:
                    data = os.read(0, 65536)
                except OSError:
                    data = b""
                if data:
                    try:
                        write_all(fd, data)
                    except OSError:
                        break
                else:
                    alive = False
            if status is None:
                done, st = os.waitpid(pid, os.WNOHANG)
                if done:
                    status = st
            if not alive and status is None and time.monotonic() - last >= 1:
                last = time.monotonic()
                if os.path.exists(LOCK):
                    idle = 0
                    os.set_blocking(fd, False)
                    try:
                        os.write(fd, b"\x04")
                    except OSError:
                        pass
                    os.set_blocking(fd, True)
                else:
                    idle += 1
                    if idle >= 3:
                        break
    finally:
        if alive:
            try:
                termios.tcsetattr(0, termios.TCSADRAIN, attrs)
            except termios.error:
                pass
    os.close(fd)
    if status is None:
        status = os.waitpid(pid, 0)[1]
    code = os.waitstatus_to_exitcode(status)
    return code if code >= 0 else 128 - code


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage : pty-keep.py <commande> [arguments…]")
    sys.exit(main(sys.argv[1:]))
