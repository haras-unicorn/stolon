use gcroots.nu *

def main [] {
  let retention_days = (r#'{{{retentionDays}}}'# | from json)

  remove-inactive-gcroots $retention_days { |link| direnv-project $link }
}

# The project of a direnv gcroot, or null for any other gcroot.
def direnv-project [link: string] {
  if not ($link | str contains "/.direnv/") {
    return null
  }

  let project = ($link | split row "/.direnv/" | first)
  if ($"($project)/.git" | path exists) { $project } else { null }
}
