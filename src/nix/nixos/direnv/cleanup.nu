def last-head-move [project: string] {
  let result = (
    as-owner $project [
      git -C $project log --walk-reflogs --date=unix --max-count=1 --format=%gd HEAD
    ]
  )
  if $result.exit_code != 0 {
    return null
  }

  let moves = ($result.stdout | parse --regex '@\{(?P<seconds>\d+)\}')
  if ($moves | is-empty) {
    return null
  }

  $moves | first | get seconds | into int
}

def main [] {
  let retention_days = (r#'{{{retentionDays}}}'# | from json)
  let seconds_per_day = 86400
  let now = (date now | format date "%s" | into int)
  let cutoff = $now - $retention_days * $seconds_per_day

  let printed = (^nix-store --gc --print-roots | complete)
  if $printed.exit_code != 0 {
    error make --unspanned {
      msg: $"nix-store failed: ($printed.stderr | str trim)"
    }
  }
  let links = (
    $printed.stdout |
    lines |
    parse "{link} -> {path}" |
    get link |
    each { |link| $link | str trim --char '"' } |
    uniq |
    where { |link| $link | str contains "/.direnv/" }
  )

  for link in $links {
    let project = ($link | split row "/.direnv/" | first)
    if not ($"($project)/.git" | path exists) {
      continue
    }

    let moved = (last-head-move $project)
    if $moved == null {
      continue
    }

    if $moved < $cutoff {
      print $"removing the gcroot of ($project)"
      let removed = (as-owner $project [rm --force $link])
      if $removed.exit_code != 0 {
        print --stderr $"could not remove ($link): ($removed.stderr | str trim)"
      }
    }
  }
}

# This runs as root, and a project belongs to whoever can change it. Its git
# config can make git start any program, and its folders can be swapped for
# links, so whatever happens in a project happens with its owner's rights. Git
# also refuses a repository that is not its owner's.
def as-owner [project: string, command: list<string>] {
  let owner = (^stat --format "%u %g" $project | str trim | split row " ")
  (
    ^setpriv --reuid ($owner | get 0) --regid ($owner | get 1) --clear-groups
      -- ...$command |
    complete
  )
}
