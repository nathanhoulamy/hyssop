#!/usr/bin/env python3
"""Tries out updating with applications of its own, beside the one that is installed and without the page of the releases.

    python3 tools/trial.py build     makes two trial versions, the second of which is the update of the first, in build/trial
    python3 tools/trial.py serve     offers them on http://127.0.0.1:8765/ of this Mac until Ctrl-C

`HyssopTrial.app` is built of this folder like the real one, and differs in this: its name, its identifier `org.hyssop.trial` and so its own
settings, a certificate that is made for it and then thrown away, and that it asks this Mac for updates, without encryption, where the
real one asks GitHub. None of that can be chosen in a program that is built: the difference is in `app/updates_from.h`.
"""
import functools
import http.server
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "build/trial"
PORT = 8765
VERSIONS = "0.1.3", "0.1.4"
# If macOS were to ask for a password, it would be on the screen of whoever works on this Mac: a tool that waits is ended.
SOON = 20


class Keychain:
    """One with certificates of its own, which goes at the end. That of the reader is not touched."""

    def __init__(self, *names):
        self.names = names

    def __enter__(self):
        def run(*words):
            subprocess.run(words, check=True, capture_output=True, timeout=SOON)
        self.folder = tempfile.TemporaryDirectory()
        self.path, word = f"{self.folder.name}/trial.keychain-db", secrets.token_hex(16)
        run("security", "create-keychain", "-p", word, self.path)
        run("security", "unlock-keychain", "-p", word, self.path)
        # it never locks itself, as macOS would then ask for the password
        run("security", "set-keychain-settings", self.path)
        for name in self.names:
            key, both = f"{self.folder.name}/key", f"{self.folder.name}/both.p12"
            run("/usr/bin/openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-pkeyopt", "ec_param_enc:named_curve", "-nodes", "-days", "365", "-subj", f"/CN={name}",
                "-addext", "keyUsage=critical,digitalSignature", "-addext", "extendedKeyUsage=critical,codeSigning", "-keyout", key, "-out", self.public(name))
            run("/usr/bin/openssl", "pkcs12", "-export", "-inkey", key, "-in", self.public(name), "-passout", f"pass:{word}", "-out", both)
            run("security", "import", both, "-k", self.path, "-P", word, "-T", "/usr/bin/codesign")
        run("security", "set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", word, self.path)
        return self

    def public(self, name):
        return f"{self.folder.name}/{name}.pem"

    def __exit__(self, *why):
        subprocess.run(["security", "delete-keychain", self.path], check=True, timeout=SOON)
        self.folder.cleanup()


def sources(to, port, version, application):
    """A copy of this folder for a program that asks this Mac for its updates."""
    for name in subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT, check=True, capture_output=True, text=True).stdout.split("\0"):
        if name and (ROOT / name).is_file():
            (to / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, to / name)
            shutil.copymode(ROOT / name, to / name)
    here = f"http://127.0.0.1:{port}"
    (to / "app/updates_from.h").write_text(f'#define LATEST_RELEASE @"{here}/latest.json"\n#define IMAGE_OF_RELEASE @"{here}/%1$@/{application.removesuffix(".app")}-%1$@.dmg"\n'
        f'#define PAGE_OF_RELEASE @"{here}/%@/"\n#define NAME_IN_IMAGE @"{application}"\n')
    change(to / "package.blood", r'^    version: "[0-9.]*"', f'    version: "{version}"')
    change(to / "app/usage.blood", r'^const VERSION: str = "[0-9.]*"', f'const VERSION: str = "{version}"')


def change(file, what, to):
    text, n = re.subn(what, to, file.read_text(), flags=re.M)
    if n == 0:
        raise SystemExit(f"trial.py: {what} is not in {file}")
    file.write_text(text)


def build():
    shutil.rmtree(OUT, ignore_errors=True)
    (OUT / "www").mkdir(parents=True)
    with Keychain("Hyssop Trial") as keys, tempfile.TemporaryDirectory() as work:
        for version in VERSIONS:
            to = Path(work) / version
            sources(to, PORT, version, "HyssopTrial.app")
            shutil.copyfile(keys.public("Hyssop Trial"), to / "packaging/certificate.pem")
            change(to / "app/preferences.blood", '"org.hyssop.Hyssop"', '"org.hyssop.trial"')
            info = to / "assets/Info.plist"
            change(info, "<string>org.hyssop.Hyssop</string>", "<string>org.hyssop.trial</string>")
            change(info, r"(<key>CFBundleName</key>\s*<string>)Hyssop<", r"\1Hyssop Trial<")
            # it never opens a PDF of its own accord
            change(info, "<string>Alternate</string>", "<string>None</string>")
            change(info, r"\A((?s:.*?)<dict>)", r"\1<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>")
            for script in ("tools/package.sh", "tools/disk_image.sh"):
                change(to / script, r"Hyssop\.app", "HyssopTrial.app")
                change(to / script, r"build/Hyssop-", "build/HyssopTrial-") if "disk" in script else None
            env = {**os.environ, "SIGN_AS": "Hyssop Trial", "SIGN_FROM": keys.path}
            for script in ("tools/package.sh", "tools/disk_image.sh"):
                subprocess.run([script], cwd=to, env=env, check=True)
            (OUT / "www" / version).mkdir()
            shutil.copyfile(to / f"build/HyssopTrial-{version}.dmg", OUT / "www" / version / f"HyssopTrial-{version}.dmg")
            subprocess.run(["/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", "-u", str(to / "build/HyssopTrial.app")], capture_output=True)
    first, second = VERSIONS
    (OUT / "www/latest.json").write_text(json.dumps({"tag_name": f"v{second}"}))
    (OUT / "www/index.html").write_text(f'<!doctype html><meta charset="utf-8"><title>Hyssop Trial</title><body style="font:18px system-ui;margin:4em">'
        f'<h1>Hyssop Trial</h1><p><a href="/{first}/HyssopTrial-{first}.dmg">Download the trial version {first}</a>')
    (OUT / "www" / second / "index.html").write_text('<!doctype html><meta charset="utf-8"><title>Hyssop Trial</title><body style="font:18px system-ui;margin:4em"><h1>What’s new</h1><p>Only the version.')
    print(f"both are in {OUT.relative_to(ROOT)}. Now: python3 tools/trial.py serve")


def serve():
    if not (OUT / "www/latest.json").exists():
        raise SystemExit("first: python3 tools/trial.py build")
    print(f"The trial is on http://127.0.0.1:{PORT}/ until Ctrl-C", flush=True)
    try:
        http.server.ThreadingHTTPServer(("127.0.0.1", PORT), functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(OUT / "www"))).serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    {"build": build, "serve": serve}.get(" ".join(sys.argv[1:]), lambda: sys.exit(__doc__))()
