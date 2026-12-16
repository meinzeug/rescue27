'use strict';
const {join} = require('node:path');
const {failure} = require('./runtime');
const {auth, bucket, db, randomId, id, check, allowed, profile, Context} = require('./shared');
const {social,makeProfile} = require('./social');
const {search,getVisible,loans} = require('./catalog');
const {mutate} = require('./lending');
const {mailbox} = require('./mail');
const {bridge} = require('./bridge');
const {teamAction,teamActions} = require('./team');
const {deleteAccount} = require('./account');

const contacts = new Set(['profile','friends','invite','preview','accept','removeFriend','block','unblock','village']);
const messages = new Set(['registerKey','removeKey','keys','mailSend','mailPull','mailDelete']);
const changes = new Set(['save','remove','replaceCode','request','approve','assign','decline','withdraw','resolve','report','return']);

async function cleanedPhoto(value,uid) {
  check(typeof value === 'string' && value.length < 2800000 && /^[a-zA-Z0-9+/]+=*$/.test(value));
  const input = Buffer.from(value,'base64');
  check(input.length <= 2*1024*1024);
  // Standalone installs only its own pinned native dependency. The Firebase
  // function resolves the same library from its normal package directory.
  const sharp = require(require.resolve('sharp',{paths:[__dirname,join(__dirname,'../standalone')]}));
  let image;
  try {
    const decoder = sharp(input,{limitInputPixels:16000000,failOn:'error'});
    const info = await decoder.metadata();
    if (!['jpeg','png','webp'].includes(info.format) || (info.pages || 1) !== 1) throw Error();
    // Decode and re-encode. No EXIF, XMP, GPS, thumbnail or original is retained.
    image = await decoder.rotate().resize({width:1280,height:1280,fit:'inside',withoutEnlargement:true})
      .jpeg({quality:82}).toBuffer();
  } catch {
    throw failure('invalid-argument','Ungültiges oder zu großes Foto.');
  }
  const path = 'photos/'+uid+'/'+randomId()+'.jpg';
  await bucket().file(path).save(image,{resumable:false,
    metadata:{contentType:'image/jpeg',cacheControl:'private, no-store'}});
  return path;
}
async function removePhoto(path) {
  if (path) await bucket().file(path).delete({ignoreNotFound:true});
}

async function rescue(request) {
  const data = request.data;
  check(data && typeof data.action === 'string');
  if (data.action === 'ping') return {ok:true};
  check(request.auth?.uid,'unauthenticated','Bitte melde dich an.');
  const uid = id(request.auth.uid);
  const user = await auth.getUser(uid).catch(error => {
    if (error.code === 'auth/user-not-found') return null;
    throw error;
  });
  allowed(user && !user.disabled);
  if (data.action === 'deleteAccount') return deleteAccount(request.auth.token,uid);
  const self = profile(uid);
  if (data.action === 'profile') {
    await db.runTransaction(async tx => {
      const doc = await tx.get(self);
      if (!doc.exists) tx.create(self,makeProfile(uid,(user.displayName || 'Freund').slice(0,60)));
    });
  }
  const uploaded = data.action === 'save' && data.photo ? await cleanedPhoto(data.photo,uid) : null;
  let result;
  try {
    result = await db.runTransaction(async tx => {
      const c = new Context(tx,uid);
      const me = await c.user(uid);
      allowed(me);
      const action = data.action;
      if (action === 'bridgePut' || action === 'bridgePull') return {response:await bridge(c,data)};
      if (teamActions.has(action)) return {response:await teamAction(c,me,data)};
      if (contacts.has(action)) return {response:await social(c,me,data)};
      if (messages.has(action)) return {response:await mailbox(c,me,data)};
      if (changes.has(action)) return mutate(c,me,data,uploaded);
      if (action === 'search') return {response:await search(c,me,data)};
      if (action === 'loans') return {response:await loans(c,me)};
      if (['detail','scan','photo'].includes(action)) return {response:await getVisible(c,me,data)};
      throw failure('invalid-argument','Unbekannte Aktion.');
    });
  } finally {
    if (uploaded && !result?.used) await removePhoto(uploaded);
  }
  if (result.oldPhoto) await removePhoto(result.oldPhoto);
  if (data.action === 'photo') {
    const [image] = await bucket().file(result.response.path).download();
    return {photo:image.toString('base64')};
  }
  return result.response;
}
module.exports = {rescue};
