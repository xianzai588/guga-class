const { test } = require('node:test');
const assert = require('node:assert/strict');
const select = require('../site/releases.js');

function release(version, names) {
  return {
    tag_name: 'v' + version,
    prerelease: version.includes('-'),
    assets: names.map(name => ({ name, browser_download_url: 'https://example.org/' + name })),
  };
}

test('正式版支持早期单个 IPA，缺少商店包时不借用完整版', () => {
  const feeds = { GitHub: [release('1.0.0', [
    'guga-1.0.0-1-full-arm64.apk', 'guga-1.0.0-ios-unsigned.ipa', 'SHA256SUMS.txt',
  ])] };
  const full = select(feeds, 'stable', 'full');
  assert.ok(full.files.arm64.GitHub);
  assert.ok(full.files.ios.GitHub);
  assert.equal(full.files.universal, undefined);
  assert.deepEqual(Object.keys(select(feeds, 'stable', 'store').files), ['sums']);
  assert.equal(select(feeds, 'preview', 'full'), null);
});

test('预览版按版本号排序，只合并同版本附件，并区分两个发行版', () => {
  const v = '2.0.1-beta.10';
  const files = ['full', 'store'].flatMap(edition =>
    ['arm64.apk', 'universal.apk', 'ios-unsigned.ipa'].map(ext =>
      'guga-' + v + '-2022-' + edition + '-' + ext));
  const feeds = {
    GitHub: [release('2.0.1-beta.9', []), release(v, files), release('2.1.0', [])],
    Gitee: [release('2.0.1-beta.9', ['guga-2.0.1-beta.9-2021-full-arm64.apk'])],
  };
  for (const edition of ['store', 'full']) {
    const chosen = select(feeds, 'preview', edition);
    assert.equal(chosen.tag, 'v' + v);
    assert.deepEqual(Object.keys(chosen.files), ['arm64', 'universal', 'ios']);
    for (const file of Object.values(chosen.files)) {
      assert.ok(file.GitHub.name.includes('-' + edition + '-'));
      assert.equal(file.Gitee, undefined);
    }
  }
  feeds.Gitee.push(release(v, [files[0], 'source.zip']));
  assert.equal(select(feeds, 'preview', 'full').files.arm64.Gitee.name, files[0]);
});

test('接口失败、草稿、源码压缩包和失配文件均不生成下载直链', () => {
  assert.equal(select({}, 'stable', 'full'), null);
  const feeds = { Gitee: [
    { ...release('3.0.0', []), draft: true }, release('adapters-20261217', []),
    release('1.2.0', ['v1.2.0.zip', 'guga-1.1.0-1-full-arm64.apk', 'guga-1.2.0-1-store-ios-unsigned.ipa']),
  ] };
  const chosen = select(feeds, 'stable', 'full');
  assert.equal(chosen.tag, 'v1.2.0');
  assert.deepEqual(chosen.files, {});
});

test('更新构建使用本次附件，不混入原预览版的通用包或其他发行版', () => {
  const original = release('2.0.1-beta.3', [
    'guga-2.0.1-beta.3-2015-full-universal.apk',
    'guga-2.0.1-beta.3-2015-store-ios-unsigned.ipa',
  ]);
  original.published_at = '2026-12-17T07:38:01Z';
  const build = release('2.0.1-beta.3-build.898606b', [
    'guga-2.0.1-beta.3-2015-full-arm64.apk',
    'guga-2.0.1-beta.3-2015-store-arm64.apk',
    'guga-2.0.1-beta.3-full-ios-unsigned.ipa',
    'SHA256SUMS.txt',
  ]);
  build.created_at = '2026-12-17T15:00:00Z';
  const feeds = { GitHub: [original], Gitee: [build, original] };
  const full = select(feeds, 'preview', 'full');
  assert.equal(full.tag, build.tag_name);
  assert.deepEqual(Object.keys(full.files), ['arm64', 'ios', 'sums']);
  assert.ok(full.files.arm64.Gitee);
  assert.ok(full.files.ios.Gitee);
  assert.equal(full.files.arm64.GitHub, undefined);
  const store = select(feeds, 'preview', 'store');
  assert.equal(store.tag, build.tag_name);
  assert.deepEqual(Object.keys(store.files), ['arm64', 'sums']);
  assert.equal(select(feeds, 'stable', 'full'), null);
});

test('同版本构建按发布时间选择，较高预览版本优先于旧版本的新构建', () => {
  const older = release('2.0.1-beta.3-build.fffffff', []);
  older.created_at = '2026-12-17T14:00:00Z';
  const newer = release('2.0.1-beta.3-build.0000000', []);
  newer.created_at = '2026-12-17T15:00:00Z';
  const feeds = { Gitee: [older, newer] };
  assert.equal(select(feeds, 'preview', 'full').tag, newer.tag_name);
  feeds.Gitee.push(release('2.0.1-beta.4', []));
  assert.equal(select(feeds, 'preview', 'full').tag, 'v2.0.1-beta.4');
});
