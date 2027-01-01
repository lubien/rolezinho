# Run in the Debian builder after mix deps.compile.
target = Tailwind.configured_target()
tailwind = Tailwind.configured_version()
esbuild = Esbuild.configured_version()

# GitHub release asset digests and npm tarballs verified against dist.integrity.
checksums = %{
  {:tailwind, "4.3.0", "linux-x64"} =>
    "73f0e5459054e5cfaa8ab6f3b940f3fbe0f13cc7fd83bc24e7c655033c203400",
  {:tailwind, "4.3.0", "linux-arm64"} =>
    "8f48dcb72be3b351c10563c5329b4638ba8516820dc3b3a1609625a166e87cbd",
  {:esbuild, "0.25.4", "linux-x64"} =>
    "387f77dd2ed4f66ab2b02150943554c6131431a7df36a62191112ec21453f009",
  {:esbuild, "0.25.4", "linux-arm64"} =>
    "987dfa55a81204e13e9d339e67bed8762db1af0906ba17b04cf8148b27bc1f0b"
}

download = fn tool, version, url, path ->
  expected = Map.fetch!(checksums, {tool, version, target})
  args = ~w(--proto =https --fail --silent --show-error --location --retry 3 --output)
  {_, 0} = System.cmd("curl", args ++ [path, url])
  {digest, 0} = System.cmd("sha256sum", [path])

  if List.first(String.split(digest)) != expected do
    Mix.raise("SHA-256 mismatch for #{tool} #{version} on #{target}")
  end
end

tailwind_url =
  "https://github.com/tailwindlabs/tailwindcss/releases/download/v#{tailwind}/tailwindcss-#{target}"

esbuild_url = "https://registry.npmjs.org/@esbuild/#{target}/-/#{target}-#{esbuild}.tgz"

download.(:tailwind, tailwind, tailwind_url, Tailwind.bin_path())
File.chmod!(Tailwind.bin_path(), 0o755)

archive = Esbuild.bin_path() <> ".tgz"
download.(:esbuild, esbuild, esbuild_url, archive)
{binary, 0} = System.cmd("tar", ["-xOzf", archive, "package/bin/esbuild"])
File.write!(Esbuild.bin_path(), binary)
File.chmod!(Esbuild.bin_path(), 0o755)
File.rm!(archive)
