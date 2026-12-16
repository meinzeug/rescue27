'use strict';
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const {ANDROID_CERT_SHA256,APPLE_TEAM_ID,INVITE_DOMAIN='friendshare.org',
  APP_ID='org.rescue27.app'} = process.env;
assert.match(INVITE_DOMAIN,/^[a-z0-9.-]+\.[a-z]{2,}$/);
assert.match(APP_ID,/^[a-z][a-z0-9_]*(\.[a-z0-9_]+)+$/);
assert.ok(ANDROID_CERT_SHA256 || APPLE_TEAM_ID,
  'Provide a verified Android SHA-256 fingerprint, Apple Team ID or both.');
const write = (target,data) => fs.writeFileSync(
  path.join(__dirname,'../public/.well-known',target), JSON.stringify(data,null,2)+'\n');
if (ANDROID_CERT_SHA256) {
  const sha = ANDROID_CERT_SHA256.replaceAll(':','').toUpperCase();
  assert.match(sha,/^[0-9A-F]{64}$/);
  write('assetlinks.json',[{relation:['delegate_permission/common.handle_all_urls'],
    target:{namespace:'android_app',package_name:APP_ID,sha256_cert_fingerprints:[sha.match(/../g).join(':')]}}]);
}
if (APPLE_TEAM_ID) {
  assert.match(APPLE_TEAM_ID,/^[A-Z0-9]{10}$/);
  write('apple-app-site-association',{applinks:{apps:[],details:[
    {appID:APPLE_TEAM_ID+'.'+APP_ID,paths:['/invite/*']}]}}
  );
}
console.log('Lokale Prüfdateien für '+INVITE_DOMAIN+' erzeugt. Keine Veröffentlichung.');
