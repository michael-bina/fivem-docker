#!/usr/bin/env python3
"""Aktualisiert fivem/resources.lock und die Server-Builds von FiveM und VMP.

Quelle ist das offizielle QBCore-Rezept fuer txAdmin. Jeder Branch wird auf den
aktuellen Commit festgeschrieben, damit jede Installation denselben Stand hat.
Braucht nur Python 3 und git.
"""
import hashlib
import json
import re
import subprocess
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RECIPE_REPO = "https://github.com/qbcore-fivem/txAdminRecipe"
QBOX_REPO = "https://github.com/Qbox-project/txAdminRecipe"
CHANGELOG = "https://changelogs-live.fivem.net/api/changelog/versions/linux/server"
VMP_BUILDS = "https://api.vmp.ir/artifact/get.php"


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "update-lock"})
    with urllib.request.urlopen(req, timeout=120) as res:
        return res.read(), res.geturl()


def commit(repo, ref):
    out = subprocess.run(
        ["git", "ls-remote", repo, f"refs/heads/{ref}" if ref else "HEAD"],
        check=True, capture_output=True, text=True).stdout.split()
    if not out:
        sys.exit(f"Branch {ref} in {repo} nicht gefunden")
    return out[0]


def tasks(text):
    """Liest die flache Taskliste des Rezepts (keine PyYAML-Abhaengigkeit)."""
    current = None
    for line in text.splitlines():
        m = re.match(r"^\s*(-\s+)?(\w+):\s*(.+?)\s*$", line)
        if not m or line.lstrip().startswith("#"):
            continue
        if m[1] and m[2] == "action":
            if current:
                yield current
            current = {}
        if current is not None:
            current[m[2]] = re.sub(r"\s+#.*$", "", m[3])
    if current:
        yield current


def release_url(url):
    """Loest 'latest' auf eine feste Version auf."""
    m = re.match(r"(https://github\.com/[^/]+/[^/]+)/releases/latest/download/(.+)", url)
    if not m:
        return url
    _, final = fetch(m[1] + "/releases/latest")
    return f"{m[1]}/releases/download/{final.rsplit('/', 1)[1]}/{m[2]}"


def main():
    sha = commit(RECIPE_REPO, "main")
    raw = f"https://raw.githubusercontent.com/qbcore-fivem/txAdminRecipe/{sha}"
    recipe = fetch(f"{raw}/qbcore.yaml")[0].decode()
    sql = fetch(f"{raw}/qbcore.sql")[0]
    qbox = f"https://raw.githubusercontent.com/Qbox-project/txAdminRecipe/{commit(QBOX_REPO, 'main')}/qbox.sql"

    steps = list(tasks(recipe))
    # Alle Branches parallel aufloesen, einzeln dauert das Minuten
    repos = {(t["src"].removesuffix(".git"), t.get("ref"))
             for t in steps if t["action"] == "download_github" and "/resources/" in t["dest"]}
    with ThreadPoolExecutor(8) as pool:
        commits = dict(zip(repos, pool.map(lambda r: commit(*r), repos)))

    rows, files, removals = [], {}, []
    for t in steps:
        dest = t.get("dest", "").removeprefix("./resources/")
        if t["action"] == "download_github" and "/resources/" in t["dest"]:
            repo = t["src"].removesuffix(".git")
            rev = commits[repo, t.get("ref")]
            path = repo.removeprefix("https://github.com/")
            rows.append(["git", dest, f"https://codeload.github.com/{path}/tar.gz/{rev}",
                         "-", t.get("subpath", "-"), "-"])
        elif t["action"] == "download_file":
            files[t["path"]] = release_url(t["url"])
        elif t["action"] == "unzip":
            url = files[t["src"]]
            if re.fullmatch(r"\[[^\]]+\]", dest):  # Archiv bringt seinen Ordner selbst mit
                dest += "/" + url.rsplit("/", 1)[1].removesuffix(".zip")
            rows.append(["zip", dest, url, hashlib.sha256(fetch(url)[0]).hexdigest(), "-", "-"])
        elif t["action"] == "remove_path" and "/resources/" in t["path"]:
            removals.append(t["path"].removeprefix("./resources/"))
    for gone in removals:
        for row in rows:
            if gone.startswith(row[1] + "/"):
                row[5] = gone[len(row[1]) + 1:]

    lines = ["# Erzeugt von tools/update_lock.py, nicht von Hand aendern.",
             f"# Rezept: {RECIPE_REPO} @ {sha}",
             "# Typ|Ziel|URL|SHA-256|Unterordner|Ausgelassen",
             "|".join(["sql", "qbcore.sql", f"{raw}/qbcore.sql",
                       hashlib.sha256(sql).hexdigest(), "-", "-"]),
             "|".join(["sql-qbox", "qbox.sql", qbox,
                       hashlib.sha256(fetch(qbox)[0]).hexdigest(), "-", "-"])]
    lines += ["|".join(r) for r in rows]
    (ROOT / "fivem/resources.lock").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(f"{len(rows)} Ressourcen festgeschrieben")

    info = json.loads(fetch(CHANGELOG)[0])
    build, url = info["recommended"], info["recommended_download"]
    digest = hashlib.sha256(fetch(url)[0]).hexdigest()
    df = ROOT / "fivem/Dockerfile"
    text = df.read_text(encoding="utf-8")
    for key, val in (("BUILD", build), ("URL", url), ("SHA256", digest)):
        text = re.sub(rf"^ARG FXSERVER_{key}=.*$", f"ARG FXSERVER_{key}={val}", text, flags=re.M)
    df.write_text(text, encoding="utf-8", newline="\n")
    print(f"FXServer Build {build} ({digest[:12]}...)")

    # VMP nennt keine Pruefsumme. Sie wird hier berechnet und haelt den Stand nur fest.
    linux = [a for a in json.loads(fetch(VMP_BUILDS)[0]) if a["type"] == 2]
    new = max(linux, key=lambda a: a["ts"])
    digest = hashlib.sha256(fetch(new["url"])[0]).hexdigest()
    dc = ROOT / "docker-compose.yml"
    text = dc.read_text(encoding="utf-8")
    for key, val in (("BUILD", f'"{new["pipeline_id"]}"'), ("URL", new["url"]), ("SHA256", digest)):
        text = re.sub(rf"^(\s+FXSERVER_{key}:) .*$", rf"\1 {val}", text, flags=re.M)
    dc.write_text(text, encoding="utf-8", newline="\n")
    print(f"VMP Build {new['pipeline_id']} ({digest[:12]}...)")


if __name__ == "__main__":
    main()
