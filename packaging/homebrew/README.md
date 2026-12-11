# Homebrew distribution

Fumes ships as a cask in a personal tap, `harshpreet931/homebrew-tap`. Users install it with:

```sh
brew install --cask harshpreet931/tap/fumes
```

Using the full `harshpreet931/tap/fumes` name also marks the cask as trusted. Homebrew 6 and later only load third-party tap code that has been trusted, either this way or with `brew trust --tap harshpreet931/tap`.

## One-time setup: create the tap

1. Create a public GitHub repo named exactly **`harshpreet931/homebrew-tap`**. Homebrew maps `user/tap` to `github.com/user/homebrew-tap`.
2. Copy `fumes.rb` from this folder to `Casks/fumes.rb` in that repo.
3. Set the version and checksum for the latest release, then commit and push:

   ```sh
   ./update-cask.sh 0.1.0 ../homebrew-tap/Casks/fumes.rb
   ```

4. Check it:

   ```sh
   brew audit --cask --new harshpreet931/tap/fumes
   brew style harshpreet931/tap/fumes
   brew install --cask harshpreet931/tap/fumes
   ```

## Computing the checksum by hand

```sh
curl -LO https://github.com/harshpreet931/fumes/releases/download/v0.1.0/Fumes.zip
shasum -a 256 Fumes.zip
```

Put the hex digest in the `sha256 "..."` line of the cask. The release workflow also prints it in the release notes.

## On each release

After the `v*` tag's release has published `Fumes.zip`, run this and push the tap:

```sh
packaging/homebrew/update-cask.sh 0.2.0 ../homebrew-tap/Casks/fumes.rb
```

`brew livecheck --cask harshpreet931/tap/fumes` reports when the tap is behind the latest GitHub release.

### Optional: let CI bump the tap automatically

1. Create a fine-grained PAT that has **Contents: read and write** on `harshpreet931/homebrew-tap` only.
2. Save it in the `fumes` repo as the secret `TAP_TOKEN`.
3. Add this job to `.github/workflows/release.yml`. Set `needs:` to the job that creates the release.

```yaml
  bump-tap:
    needs: release
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/checkout@v4
        with:
          repository: harshpreet931/homebrew-tap
          token: ${{ secrets.TAP_TOKEN }}
          path: tap
      - run: packaging/homebrew/update-cask.sh "${GITHUB_REF_NAME}" tap/Casks/fumes.rb
      - working-directory: tap
        run: |
          git config user.name  "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
          git commit -am "fumes ${GITHUB_REF_NAME#v}"
          git push
```

## Gatekeeper and quarantine

Fumes is ad-hoc signed and **not notarized**. Homebrew marks everything it downloads as quarantined. Because of that, macOS blocks the first launch until the user clicks **System Settings > Privacy & Security > Open Anyway**. On macOS 15 and later, right-click > Open no longer bypasses this, so that is the only path short of removing the quarantine attribute by hand. The cask's `caveats` explain this step.

The cask deliberately does **not** strip the quarantine attribute in a `postflight`. Homebrew removed `--no-quarantine` because it "does not wish to easily provide circumvention to macOS security features". Homebrew 7 also deprecates Ruby `*flight` blocks; third-party taps can keep using them only until 11 Dec 2027. A tap that quietly bypasses Gatekeeper would work against both of those decisions. To remove the first-launch prompt, the real fix is to notarize the app with a Developer ID.
