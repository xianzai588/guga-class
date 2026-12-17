// Keep selection independent of the DOM so the two feeds can be tested together.
function selectGugaRelease(feeds, channel, edition) {
  const versions = new Map();
  const buildSuffix = /-build\.[a-f0-9]{7,40}$/;
  for (const [source, releases] of Object.entries(feeds)) {
    if (!Array.isArray(releases)) continue;
    for (const release of releases) {
      if (!release || release.draft) continue;
      const tag = String(release.tag_name || '').replace(/^v/i, '');
      const match = /^(\d+\.\d+\.\d+)(?:-((?:alpha|beta|rc)\.?\d+))?(?:-build\.([a-f0-9]{7,40}))?$/.exec(tag);
      if (!match) continue;
      const preview = Boolean(match[2] || match[3] || release.prerelease);
      if (preview !== (channel === 'preview')) continue;
      if (!versions.has(tag)) versions.set(tag, {});
      versions.get(tag)[source] = release;
    }
  }
  const latestDate = tag => Math.max(0, ...Object.values(versions.get(tag)).map(release =>
    Date.parse(release.published_at || release.created_at) || 0
  ));
  const version = [...versions.keys()].sort((a, b) =>
    b.replace(buildSuffix, '').localeCompare(a.replace(buildSuffix, ''), 'en', { numeric: true }) ||
    latestDate(b) - latestDate(a) || b.localeCompare(a, 'en', { numeric: true })
  )[0];
  if (!version) return null;

  // A mirror can lag behind or contain only source archives. Never substitute
  // a different release, edition or architecture for a missing file.
  const sources = versions.get(version);
  const packageVersion = version.replace(buildSuffix, '');
  const files = {};
  for (const [source, release] of Object.entries(sources)) {
    if (!Array.isArray(release.assets)) continue;
    for (const asset of release.assets) {
      if (!asset || !/^https:\/\//i.test(asset.browser_download_url)) continue;
      const name = String(asset.name || '');
      const prefix = 'guga-' + packageVersion + '-';
      const suffix = name.startsWith(prefix)
        ? name.slice(prefix.length).replace(/^\d+-/, '') : '';
      let kind;
      if (name === 'SHA256SUMS.txt') kind = 'sums';
      if (suffix === edition + '-arm64.apk') kind = 'arm64';
      if (suffix === edition + '-universal.apk') kind = 'universal';
      if (suffix === edition + '-ios-unsigned.ipa') kind = 'ios';
      // 1.0.0 shipped a single IPA without an edition in its filename.
      if (version === '1.0.0' && edition === 'full' && suffix === 'ios-unsigned.ipa') kind = 'ios';
      if (kind) (files[kind] ??= {})[source] = asset;
    }
  }
  const release = sources.GitHub || sources.Gitee;
  return {
    tag: 'v' + version,
    date: release.published_at || release.created_at,
    notes: release.body || sources.Gitee?.body || '',
    files,
  };
}

if (typeof module !== 'undefined') module.exports = selectGugaRelease;
