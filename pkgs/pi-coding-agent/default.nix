# pi, the coding agent harness: the published npm tarball plus a vendored package-lock.json, so every
# dependency is pinned by hash and nothing is resolved at install or run time (it used to be npx).
# dist/ ships prebuilt: no build step, no install scripts.
# Bump: set `version`, `src.hash` (npm view @earendil-works/pi-coding-agent@<v> dist.integrity), then
#   curl -sL <tarball> | tar -xz && cd package
#   jq 'del(.devDependencies)' package.json > p && mv p package.json
#   npm install --package-lock-only --ignore-scripts && cp package-lock.json <here>
# and set npmDepsHash = lib.fakeHash once to read the real one from the build error.
{
  lib,
  buildNpmPackage,
  fetchurl,
  nodejs_22,
  jq,
  makeWrapper,
  fd,
  ripgrep,
}:
buildNpmPackage rec {
  pname = "pi-coding-agent";
  version = "1.6.0";

  src = fetchurl {
    url = "https://registry.npmjs.org/@earendil-works/pi-coding-agent/-/pi-coding-agent-${version}.tgz";
    hash = "sha512-zX1BVEsshx7A2MRuQ6jfr3RJGWw4Wn+vLq5ZfmlvS1RskhRmByaSZVXH/zcwRrWHO7qPgs98pNCbPOEti/t0fQ==";
  };

  nodejs = nodejs_22; # engines: node >= 22.19
  npmDepsHash = "sha256-AnJbV0+bRYJwFHwWfPtt6HXacg4zwKoHmkSNYYhnrP8=";

  # The lockfile was generated without devDependencies (not needed: dist/ is prebuilt)
  postPatch = ''
    cp ${./package-lock.json} package-lock.json
    ${lib.getExe jq} 'del(.devDependencies)' package.json > package.json.new
    mv package.json.new package.json
  '';

  dontNpmBuild = true;
  npmRebuildFlags = [ "--ignore-scripts" ]; # @google/genai, protobufjs: postinstall not needed

  nativeBuildInputs = [ makeWrapper ];
  # node for anything pi spawns; fd/rg so pi doesn't download its own
  postFixup = ''
    wrapProgram $out/bin/pi --prefix PATH : ${
      lib.makeBinPath [
        nodejs_22
        fd
        ripgrep
      ]
    }
  '';

  meta = {
    description = "pi coding agent (terminal AI harness)";
    homepage = "https://www.npmjs.com/package/@earendil-works/pi-coding-agent";
    license = lib.licenses.mit;
    mainProgram = "pi";
  };
}
