# What the gcroot cleanups share. A cleanup says which project a gcroot
# belongs to, and this removes the gcroots of the inactive projects.

# Removes the gcroots of the projects whose git HEAD has not moved for the
# retention days. The closure gets the path of a gcroot, and gives the folder
# of its project, or null to leave the gcroot alone.
export def remove-inactive-gcroots [
  retention_days: int
  project_of: closure
] {
  let seconds_per_day = 86400
  let now = (date now | format date "%s" | into int)
  let cutoff = $now - $retention_days * $seconds_per_day

  for link in (gcroot-links) {
    let project = (do $project_of $link)
    if $project == null {
      continue
    }

    let moved = (last-head-move $project)
    if $moved == null {
      continue
    }

    if $moved < $cutoff {
      print $"removing the gcroot ($link)"
      let removed = (as-owner $project [rm --force $link])
      if $removed.exit_code != 0 {
        print --stderr $"could not remove ($link): ($removed.stderr | str trim)"
      }
    }
  }
}

def gcroot-links [] {
  let printed = (^nix-store --gc --print-roots | complete)
  if $printed.exit_code != 0 {
    error make --unspanned {
      msg: $"nix-store failed: ($printed.stderr | str trim)"
    }
  }
  (
    $printed.stdout |
    lines |
    parse "{link} -> {path}" |
    get link |
    each { |link| $link | str trim --char '"' } |
    uniq |
    where { |link| ($link | path type) == "symlink" }
  )
}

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
