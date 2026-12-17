# The CI build

`android-release.yml` is the workflow that builds the unsigned release APK on a
GitHub runner. It has to live at `.github/workflows/android-release.yml` in the
repository root, because GitHub only runs workflows from there; its steps use
`working-directory: android` to reach this project.

It sits here because the token that pushed this tree carries the `repo` scope
but not `workflow`, and GitHub refuses a push that creates or changes a file
under `.github/workflows` without it:

    ! [remote rejected] HEAD -> main (refusing to allow an OAuth App to
      create or update workflow `.github/workflows/android-release.yml`
      without `workflow` scope)

Copy it into place from a session that has that scope, then run it from the
Actions tab (it also runs on any push that touches `android/**`).
