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
