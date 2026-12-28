# p4runtime-shell upstream identity

- Repository: `https://github.com/p4lang/p4runtime-shell`
- Tag: `v0.0.6`
- Commit: `bd97fb1c4b42d216fb7e601b14ff3ddee2596f14`
- Package: `p4runtime-shell==0.0.6`
- License: Apache-2.0

Release validationではtagをfloating referenceとして使用せず、次のように固定commitを取得して
tagのpeeled commitと一致することを確認する。

```bash
git clone --no-checkout https://github.com/p4lang/p4runtime-shell.git SOURCE
git -C SOURCE checkout --detach bd97fb1c4b42d216fb7e601b14ff3ddee2596f14
test "$(git -C SOURCE rev-parse HEAD)" = bd97fb1c4b42d216fb7e601b14ff3ddee2596f14
test "$(git -C SOURCE rev-list -n 1 v0.0.6)" = bd97fb1c4b42d216fb7e601b14ff3ddee2596f14
```

Upstream sourceとPyPI packageは同じversion 0.0.6として検証した。Repositoryにはupstream source、
wheel、site-packagesを収録しない。Third-party dependenciesはそれぞれのupstream licenseに従い、
本repositoryの配布物として再配布しない。
