#!/usr/bin/env python3
"""Pages index.html de la zone de téléchargement d'outils-autolisp sur poseidon.

Reprise de scripts/gen-release-index.py de clautolisp, pour l'arborescence
  ogamita/outils-autolisp/              page du projet
  ogamita/outils-autolisp/releases/     liste des releases
  ogamita/outils-autolisp/releases/<v>/ archives d'une release

Usage :
  gen-release-index.py --version <dir> <version>
      écrit <dir>/index.html, la page de la release dont <dir> contient
      les archives (le miroir la construit depuis l'ensemble collecté) ;
  gen-release-index.py --root-index <fichier> <version>...
      écrit la liste des releases dans <fichier> (le miroir lit les
      versions sur le serveur : il n'a pas de copie de l'arborescence) ;
  gen-release-index.py --project-index <fichier>
      écrit la page du projet, qui renvoie vers les releases.
"""
import html
import os
import sys

NAME = "outils-autolisp"
SOURCE = "https://gitlab.com/ogamita/outils-autolisp"
CSS = ("body{font:16px/1.5 system-ui,sans-serif;max-width:48rem;margin:3rem auto;padding:0 1rem;color:#222}"
       "h1{font-size:1.6rem}a{color:#0645ad;text-decoration:none}a:hover{text-decoration:underline}"
       "nav{color:#888;font-size:.9rem;margin-bottom:1.2rem}ul{list-style:none;padding:0}"
       "li{margin:.6rem 0}table{border-collapse:collapse;width:100%}"
       "td{padding:.45rem .6rem;border-bottom:1px solid #eee}td.s{text-align:right;color:#555;white-space:nowrap}"
       "code{background:#f4f4f4;padding:.1rem .3rem;border-radius:4px}footer{margin-top:2rem;color:#888;font-size:.85rem}")
FOOTER = '<footer><a href="%s">source</a></footer>' % SOURCE


def page(title, nav, body):
    return ("<!doctype html><html lang=fr><head><meta charset=utf-8>"
            '<meta name=viewport content="width=device-width, initial-scale=1">\n'
            "<title>%s</title><style>%s</style></head><body>\n"
            "<nav>%s</nav>\n%s\n%s\n</body></html>\n"
            % (html.escape(title), CSS, nav, body, FOOTER))


def human(n):
    n = float(n)
    for u in ("o", "Kio", "Mio", "Gio"):
        if n < 1024:
            return f"{n:.0f} {u}" if u == "o" else f"{n:.1f} {u}"
        n /= 1024
    return f"{n:.1f} Tio"


def vkey(v):
    try:
        return tuple(int(x) for x in v.split("."))
    except ValueError:
        return (0,)


def write(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def write_version_page(d, version):
    files = sorted(f for f in os.listdir(d)
                   if os.path.isfile(os.path.join(d, f)) and f != "index.html")
    rows = "".join('<tr><td><a href="%s">%s</a></td><td class="s">%s</td></tr>'
                   % (html.escape(f), html.escape(f),
                      human(os.path.getsize(os.path.join(d, f))))
                   for f in files) or "<tr><td>(vide)</td></tr>"
    body = ("<h1>%s %s</h1>\n"
            "<p>Archives de la release. Les bibliothèques, la documentation et "
            "les programmes se déballent dans un <code>$PREFIX</code> ; "
            "l'archive <code>-all</code> réunit toutes les autres. "
            "<code>SHA256SUMS</code> permet de contrôler les téléchargements."
            "</p>\n<table>%s</table>"
            % (NAME, html.escape(version), rows))
    nav = ('<a href="../">&larr; releases</a> &middot; <a href="../../">%s</a>'
           ' &middot; <a href="../../../">ogamita</a>' % NAME)
    write(os.path.join(d, "index.html"),
          page("%s %s" % (NAME, version), nav, body))


def write_root_index(path, versions):
    versions = sorted(set(versions), key=vkey, reverse=True)
    items = "".join('<li><a href="%s/">%s %s</a></li>'
                    % (html.escape(v), NAME, html.escape(v))
                    for v in versions) or "<li>(aucune release)</li>"
    nav = '<a href="../">&larr; %s</a> &middot; <a href="../../">ogamita</a>' % NAME
    write(path, page("%s — releases" % NAME, nav,
                     "<h1>%s &mdash; releases</h1><ul>%s</ul>" % (NAME, items)))


def write_project_index(path):
    nav = '<a href="../">&larr; ogamita</a>'
    body = ("<h1>%s</h1>\n<p>Bibliothèques et outils AutoLISP.</p>\n<ul>"
            '<li><a href="releases/">Releases</a></li>'
            '<li><a href="%s">Sources</a></li></ul>' % (NAME, SOURCE))
    write(path, page(NAME, nav, body))


def main(argv):
    if argv[1:2] == ["--version"] and len(argv) == 4:
        write_version_page(argv[2], argv[3])
        print("page de la release %s générée" % argv[3])
    elif argv[1:2] == ["--root-index"] and len(argv) >= 3:
        write_root_index(argv[2], argv[3:])
        print("liste des releases générée (%d release(s))" % len(set(argv[3:])))
    elif argv[1:2] == ["--project-index"] and len(argv) == 3:
        write_project_index(argv[2])
        print("page du projet générée")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
