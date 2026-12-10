#!/bin/bash
# Build the signed apt repository site from pool/ into site/.
#
#   scripts/build-site.sh                 pool/ -> site/
#   SIGNING_KEY=<keyid> scripts/build-site.sh   pick the key, if the keyring has several
#
# Needs apt-ftparchive (apt-utils), gpg with the secret signing key in the
# keyring (GNUPGHOME), gzip and xz. The publish workflow imports the key from
# the APT_SIGNING_KEY secret and runs this.
#
# One suite, "stable"; one component per project: each directory in pool/
# (pool/govor, pool/vitallis2, ...) is a component of that name. Producers
# only add .debs to their directory; this script owns everything else.
#
# The site's layout:
#   pool/<component>/*.deb                            the packages
#   dists/stable/<component>/binary-<arch>/Packages[.gz,.xz]
#                                                     per architecture: that
#                                                     arch's packages plus the
#                                                     Architecture: all ones
#   dists/stable/Release, dists/stable/InRelease      the checksums, signed
#   keyring.asc                                       the public key, for a box
#   index.html                                        what to type, for a human
#
# apt fetches a package from the site's root plus its Filename, so the indexes
# are built from the root (Filename: pool/<component>/<deb>).

set -euo pipefail

cd "$(dirname "$0")/.."

URL=https://tanodzh.github.io/apt-repo
SUITE=stable
# Every architecture a box may have. An arch with no packages of its own still
# gets an index (holding the Architecture: all ones): apt skips, with a notice,
# a repository whose Release doesn't name the box's architecture.
ARCHES="amd64 arm64 armhf i386"

for tool in apt-ftparchive gpg gzip xz; do
    command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool not found" >&2; exit 1; }
done
[ "$(gpg --list-secret-keys --with-colons 2>/dev/null | grep -c '^sec')" -ge 1 ] || {
    echo "error: no secret key in the keyring (GNUPGHOME=${GNUPGHOME:-default}) -- import the signing key first" >&2
    exit 1
}

shopt -s nullglob
components=()
for dir in pool/*/; do
    comp=$(basename "$dir")
    debs=("$dir"*.deb)
    if [ ${#debs[@]} -gt 0 ]; then
        components+=("$comp")
    else
        echo "note: pool/$comp has no .debs, left out"
    fi
done
[ ${#components[@]} -gt 0 ] || { echo "error: no .debs anywhere under pool/" >&2; exit 1; }

rm -rf site
dist=site/dists/$SUITE
for comp in "${components[@]}"; do
    for arch in $ARCHES; do
        out=$dist/$comp/binary-$arch
        mkdir -p "$out"
        # --arch keeps <arch> and all packages (by their _<arch>.deb name).
        apt-ftparchive --arch "$arch" packages "pool/$comp" > "$out/Packages"
        gzip -9nkf "$out/Packages"
        xz -9kf "$out/Packages"
    done
done

( cd "$dist" && apt-ftparchive \
    -o APT::FTPArchive::Release::Origin=tanodzh \
    -o APT::FTPArchive::Release::Label=tanodzh \
    -o APT::FTPArchive::Release::Suite=$SUITE \
    -o APT::FTPArchive::Release::Codename=$SUITE \
    -o APT::FTPArchive::Release::Architectures="$ARCHES" \
    -o APT::FTPArchive::Release::Components="${components[*]}" \
    release . > Release )

sign=(--batch --yes --clearsign --output InRelease Release)
[ -n "${SIGNING_KEY:-}" ] && sign=(-u "$SIGNING_KEY" "${sign[@]}")
( cd "$dist" && gpg "${sign[@]}" && gpg --verify InRelease )

fpr=$(gpg --list-secret-keys ${SIGNING_KEY:+"$SIGNING_KEY"} --with-colons | awk -F: '$1 == "fpr" { print $10; exit }')
gpg --armor --export "$fpr" > site/keyring.asc

cp -a pool site/

# A page for a human who opens the URL.
{
    cat <<EOF
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>tanodzh apt repository</title>
</head>
<body>
  <h1>tanodzh apt repository</h1>
  <p>Components: ${components[*]}</p>
  <p>For a box, not a browser (list only the components it needs):</p>
  <pre>curl -fsSL $URL/keyring.asc -o /etc/apt/keyrings/tanodzh.asc
echo "deb [signed-by=/etc/apt/keyrings/tanodzh.asc] $URL/ $SUITE ${components[*]}" &gt; /etc/apt/sources.list.d/tanodzh.list
apt-get update</pre>
  <h2>Packages</h2>
  <ul>
EOF
    for comp in "${components[@]}"; do
        for deb in pool/"$comp"/*.deb; do
            echo "    <li>$comp: <a href=\"$deb\">$(basename "$deb")</a></li>"
        done
    done
    cat <<'EOF'
  </ul>
</body>
</html>
EOF
} > site/index.html

echo "== site built: ${#components[@]} components (${components[*]})"
( cd site && find . -type f | sort )
