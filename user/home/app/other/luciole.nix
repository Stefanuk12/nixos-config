{ config, lib, pkgs, inputs, ... }:

let
  # Kept at the top of Places, in this order, above a separator.
  pins = [
    "${config.home.homeDirectory}/Documents/Backup/GitHub"
  ];

  # Edits the live files instead of owning them: gtk.gtk3.bookmarks would make the bookmarks
  # read-only and break pinning from the UI, and state.toml also holds Luciole's tabs and history.
  # Separators are tracked by the row below them, so ones added in the UI survive reordering.
  placePins = pkgs.writers.writePython3 "luciole-place-pins" {
    libraries = [ pkgs.python3Packages.tomlkit ];
    flakeIgnore = [ "E501" ];
  } ''
    import os
    import sys
    import tomlkit

    bookmarks_path, state_path, *uris = sys.argv[1:]


    def write(path, text):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = path + ".tmp"
        with open(tmp, "w") as f:
            f.write(text)
        os.replace(tmp, path)


    def uri_of(line):
        return line.split(" ", 1)[0]


    lines = []
    if os.path.exists(bookmarks_path):
        with open(bookmarks_path) as f:
            lines = [line.rstrip("\n") for line in f if line.strip()]
    first = {}
    for line in lines:
        first.setdefault(uri_of(line), line)
    pinned = [first.get(u, u) for u in uris]
    new_lines = pinned + [line for u, line in first.items() if u not in uris]
    if new_lines != lines:
        write(bookmarks_path, "\n".join(new_lines) + "\n")

    if not os.path.exists(state_path):
        sys.exit(0)
    with open(state_path) as f:
        original = f.read()
    doc = tomlkit.parse(original)
    if not doc.get("places_customized") or "bookmarks" not in doc:
        sys.exit(0)

    old = [dict(row) for row in doc["bookmarks"]]
    heads = doc.get("place_separator_headings", {})
    anchors = [
        (old[s]["uri"], str(heads.get(str(s), "")))
        for s in doc.get("place_separators", [])
        if 0 < s < len(old)
    ]

    by_uri = {row["uri"]: row for row in old}
    top = [by_uri.get(u, {"label": os.path.basename(u.rstrip("/")), "uri": u}) for u in uris]
    rows = top + [row for row in old if row["uri"] not in uris]
    order = [row["uri"] for row in rows]

    separators = {}
    for uri, heading in anchors:
        i = order.index(uri)
        if i > 0:
            separators.setdefault(i, heading)
    if 0 < len(top) < len(rows):
        separators.setdefault(len(top), "")

    table = tomlkit.aot()
    for row in rows:
        entry = tomlkit.table().add("label", row["label"]).add("uri", row["uri"])
        if "icon" in row:
            entry.add("icon", row["icon"])
        table.append(entry)
    doc["bookmarks"] = table
    doc.pop("place_separators", None)
    doc.pop("place_separator_headings", None)
    if separators:
        doc["place_separators"] = sorted(separators)
        headings = {str(i): h for i, h in sorted(separators.items()) if h}
        if headings:
            doc["place_separator_headings"] = headings

    if tomlkit.dumps(doc) != original:
        write(state_path, tomlkit.dumps(doc))
  '';
in
{
  imports = [ inputs.luciole.homeModules.default ];

  programs.luciole.enable = true;

  xdg.mimeApps.defaultApplications."inode/directory" = "dev.noctalia.luciole.desktop";

  # A user portals.conf replaces hyprland-portals.conf wholesale, so its default is restated.
  xdg.portal.config.common = {
    default = [ "hyprland" "gtk" ];
    "org.freedesktop.impl.portal.FileChooser" = [ "luciole" ];
  };

  home.activation.lucioleBookmarks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${placePins} \
      "${config.xdg.configHome}/gtk-3.0/bookmarks" \
      "${config.xdg.stateHome}/luciole/state.toml" \
      ${lib.escapeShellArgs (map (p: "file://${p}") pins)}
  '';
}
