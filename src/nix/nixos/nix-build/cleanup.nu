use gcroots.nu *

def main [] {
  let retention_days = (r#'{{{retentionDays}}}'# | from json)

  remove-inactive-gcroots $retention_days { |link| result-project $link }
}

# The project of a result gcroot, or null for any other gcroot. A result gcroot
# is in a git repository, and its name or a folder on the way to it from the
# top of the repository starts with "result", as what `nix build` makes does.
def result-project [link: string] {
  let project = (repository-of $link)
  if $project == null {
    return null
  }

  let inside = ($link | path relative-to $project | path split)
  if ($inside | any { |name| $name | str starts-with "result" }) {
    $project
  } else {
    null
  }
}

# The nearest folder above the path that holds a git repository, or null.
def repository-of [path: string] {
  let parent = ($path | path dirname)
  if $parent == $path {
    return null
  }

  if ($parent | path join ".git" | path exists) {
    $parent
  } else {
    repository-of $parent
  }
}
