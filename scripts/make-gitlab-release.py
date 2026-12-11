#!/usr/bin/env python3
"""Crée la page GitLab Release d'un tag release-M.m.d, liens vers poseidon.

    python3 scripts/make-gitlab-release.py release-1.12.2 --dry-run
    python3 scripts/make-gitlab-release.py release-1.12.2
    python3 scripts/make-gitlab-release.py release-1.12.2 --update

Reprise de scripts/make-gitlab-release.py de clautolisp. Les fichiers de
la release ne sont pas téléversés sur GitLab : collect:release les a copiés
sur poseidon (scripts/mirror-release-to-poseidon.sh), et la page ne porte
que des liens vers cette copie durable.

  * La liste des fichiers vient de manifest-release-assets.txt, écrit par
    `make collect-artefacts' : celui de l'artefact du job collect:release
    du tag, ou un fichier local (--manifest).
  * Chaque lien est téléchargé avant publication ; un seul lien mort, ou
    qui sert du HTML, et rien n'est publié.
  * La description est la section de la version dans RELEASE_NOTES.org,
    convertie en Markdown (ou --description-file).
"""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

PROJECT = "ogamita%2Foutils-autolisp"
NAME = "outils-autolisp"
POSEIDON = "https://poseidon.informatimago.com/ogamita/outils-autolisp/releases"
ARTEFACT_DIR = "dist/combined"
MANIFEST = "manifest-release-assets.txt"
ROOT = Path(__file__).resolve().parent.parent


def api(path, method="GET", body=None):
    cmd = ["glab", "api", f"projects/{PROJECT}/{path}"]
    if method != "GET":
        cmd += ["--method", method]
    if body is not None:
        cmd += ["--input", "-", "--header", "Content-Type: application/json"]
    proc = subprocess.run(cmd, input=json.dumps(body) if body is not None else None,
                          capture_output=True, text=True)
    if proc.returncode != 0:
        sys.exit(f"erreur : {method} {path} : {proc.stderr.strip()}")
    return json.loads(proc.stdout) if proc.stdout.strip() else {}


def exists(path):
    return subprocess.run(["glab", "api", f"projects/{PROJECT}/{path}"],
                          capture_output=True).returncode == 0


def collect_job(tag):
    """Le job collect:release du pipeline du tag ; il doit avoir réussi."""
    pipelines = api(f"pipelines?ref={tag}&per_page=20")
    if not pipelines:
        sys.exit(f"erreur : aucun pipeline pour {tag} -- le tag est-il poussé ?")
    pipeline = pipelines[0]
    jobs = api(f"pipelines/{pipeline['id']}/jobs?per_page=100")
    found = [j for j in jobs if j["name"] == "collect:release"]
    if not found:
        sys.exit(f"erreur : le pipeline {pipeline['id']} n'a pas de collect:release")
    job = found[0]
    if job["status"] != "success":
        sys.exit(f"erreur : collect:release est {job['status']}, pas success")
    return pipeline["id"], job["id"]


def manifest_from_job(job_id):
    proc = subprocess.run(
        ["glab", "api",
         f"projects/{PROJECT}/jobs/{job_id}/artifacts/{ARTEFACT_DIR}/{MANIFEST}"],
        capture_output=True, text=True)
    if proc.returncode != 0:
        sys.exit(f"erreur : pas de {MANIFEST} dans l'artefact du job {job_id}")
    return [n.strip() for n in proc.stdout.splitlines() if n.strip()]


def verify(url):
    """Télécharge le début du fichier : ce que recevrait un utilisateur."""
    fmt = "%{http_code} %{content_type}"
    proc = subprocess.run(
        ["curl", "-sSL", "-r", "0-1023", "-o", "/dev/null", "-w", fmt, url],
        capture_output=True, text=True)
    if proc.returncode != 0:
        return False, f"échec de curl : {proc.stderr.strip()}"
    parts = proc.stdout.split()
    code = parts[0] if parts else "?"
    ctype = parts[1] if len(parts) > 1 else "?"
    if "text/html" in ctype:
        return False, f"HTTP {code} sert du {ctype}, pas le fichier"
    if code not in ("200", "206"):
        return False, f"HTTP {code} ({ctype})"
    return True, f"HTTP {code} {ctype}"


def org_to_markdown(text):
    """Conversion minimale du balisage org des notes de version."""
    out = []
    for line in text.splitlines():
        # Comme org : le = fermant est suivi d'un blanc, d'une ponctuation
        # ou de la fin de ligne ; le contenu peut contenir des = (=ONLY=x=).
        line = re.sub(r"(?:^|(?<=[\s(\[«'\"]))=(\S(?:.*?\S)?)=(?=[\s.,;:!?)\]»'\"]|$)",
                      r"`\1`", line)
        line = re.sub(r"(?<![\w*])\*([^*\n]+?)\*(?![\w*])", r"**\1**", line)
        out.append(line)
    return "\n".join(out).strip() + "\n"


def release_notes(version):
    """La section « * <version> » de RELEASE_NOTES.org, en Markdown."""
    text = (ROOT / "RELEASE_NOTES.org").read_text(encoding="utf-8").replace("\r", "")
    m = re.search(r"^\* " + re.escape(version) + r"[ \t]*\n(.*?)(?=^\* |\Z)",
                  text, re.M | re.S)
    if not m:
        sys.exit(f"erreur : pas de section « * {version} » dans RELEASE_NOTES.org")
    return org_to_markdown(m.group(1))


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("tag", help="le tag de release, par exemple release-1.12.2")
    ap.add_argument("--dry-run", action="store_true",
                    help="vérifie les liens et affiche la description ; ne publie rien")
    ap.add_argument("--update", action="store_true",
                    help="remplace liens et description d'une release existante")
    ap.add_argument("--manifest",
                    help="manifest-release-assets.txt local, au lieu de celui du "
                         "job collect:release du tag")
    ap.add_argument("--description-file",
                    help="description en Markdown, au lieu de RELEASE_NOTES.org")
    args = ap.parse_args()

    tag = args.tag
    if not re.fullmatch(r"release-\d+\.\d+\.\d+", tag):
        sys.exit(f"erreur : {tag} n'est pas un tag release-M.m.d")
    version = tag[len("release-"):]

    if args.manifest:
        names = [n.strip() for n in Path(args.manifest).read_text().splitlines()
                 if n.strip()]
        print(f"fichiers du manifeste local {args.manifest}")
    else:
        pipeline_id, job_id = collect_job(tag)
        print(f"pipeline {pipeline_id}, job collect:release {job_id}")
        names = manifest_from_job(job_id)
    if not names:
        sys.exit("erreur : manifeste vide")
    print(f"{len(names)} fichier(s)")

    links, bad = [], []
    for name in names:
        url = f"{POSEIDON}/{version}/{name}"
        ok, detail = verify(url)
        print(f"  {'ok  ' if ok else 'ÉCHEC'} {name} : {detail}")
        if ok:
            links.append({"name": name, "url": url, "link_type": "package"})
        else:
            bad.append(name)
    if bad:
        sys.exit(f"erreur : {len(bad)} lien(s) ne servent pas leur fichier ; "
                 "rien n'est publié : " + ", ".join(bad))

    if args.description_file:
        description = Path(args.description_file).read_text(encoding="utf-8")
    else:
        description = release_notes(version)
    description += (f"\nArchives : {POSEIDON}/{version}/ "
                    "(`SHA256SUMS` permet de contrôler les téléchargements).\n")

    if args.dry_run:
        print("--- description ---")
        print(description)
        print(f"essai : {len(links)} lien(s) vérifié(s), rien n'est publié")
        return

    if exists(f"releases/{tag}"):
        if not args.update:
            sys.exit(f"erreur : la release {tag} existe ; --update pour la remplacer")
        for link in api(f"releases/{tag}")["assets"]["links"]:
            api(f"releases/{tag}/assets/links/{link['id']}", "DELETE")
        for link in links:
            api(f"releases/{tag}/assets/links", "POST", link)
        api(f"releases/{tag}", "PUT", {"description": description})
        print(f"release {tag} mise à jour : {len(links)} lien(s)")
    else:
        api("releases", "POST",
            {"name": f"{NAME} {version}", "tag_name": tag,
             "description": description, "assets": {"links": links}})
        print(f"release {tag} créée : {len(links)} lien(s)")


if __name__ == "__main__":
    main()
