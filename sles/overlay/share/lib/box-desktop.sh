# omageeko-sles: launcher metadata for apps exported from the userland distroboxes.
#
# distrobox-export's default label appends " (on <box>)" to every Name* line,
# i.e. to both the launcher title and its GenericName subtitle (Omarchy's menu
# and dock show Name as the label and GenericName as the subtitle). The box
# helpers export with `--export-label none` and then call this to keep Name
# clean and move the container only into the subtitle:
#   Name=OpenCode Desktop
#   GenericName=AI Coding Agent · distrobox (omageeko-tw)
# desktop-names.tsv (<desktop-id><TAB><Name>) can override the display name when
# the package's own Name collides with an existing entry.

omageeko_box_desktop_relabel() {
  local file=$1 box=$2 id=$3 data override tmp
  data="${XDG_DATA_HOME:-$HOME/.local/share}/omageeko/desktop-names.tsv"
  override=""
  [[ -r $data ]] && override=$(awk -F'\t' -v id="$id" '!/^#/ && $1 == id { print $2; exit }' "$data")
  tmp=$(mktemp "${file}.XXXXXX") || return 1
  awk -v box="$box" -v override="$override" '
    BEGIN { section = ""; generic = 0 }
    /^\[/ {
      if (section == "[Desktop Entry]" && !generic) {
        print "GenericName=Distrobox app (" box ")"
      }
      section = $0
      print
      next
    }
    section == "[Desktop Entry]" && /^Name=/ {
      if (override != "") print "Name=" override
      else print
      next
    }
    section == "[Desktop Entry]" && /^GenericName=/ {
      generic = 1
      value = substr($0, length("GenericName=") + 1)
      if (value == "") print "GenericName=Distrobox app (" box ")"
      else print "GenericName=" value " · distrobox (" box ")"
      next
    }
    { print }
    END {
      if (section == "[Desktop Entry]" && !generic) {
        print "GenericName=Distrobox app (" box ")"
      }
    }
  ' "$file" > "$tmp" && mv -- "$tmp" "$file"
}
