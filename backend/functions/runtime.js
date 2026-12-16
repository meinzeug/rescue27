'use strict';

const {AsyncLocalStorage} = require('node:async_hooks');
const scope = new AsyncLocalStorage();
let cloud;

// Domain code is shared verbatim by both transports. Bind to the request,
// never to the last service constructed in a process.
function runtime() {
  const local = scope.getStore();
  if (local) return local;
  if (process.env.RESCUE27_SELFHOST === '1') throw Error('Missing local service context');
  if (!cloud) {
    const {initializeApp} = require('firebase-admin/app');
    const {getFirestore,FieldPath,FieldValue,Timestamp} = require('firebase-admin/firestore');
    const {getStorage} = require('firebase-admin/storage');
    const {getAuth} = require('firebase-admin/auth');
    const {HttpsError} = require('firebase-functions/v2/https');
    initializeApp();
    cloud = {db:getFirestore(),auth:getAuth(),bucket:()=>getStorage().bucket(),
      FieldPath,FieldValue,Timestamp,HttpsError};
  }
  return cloud;
}

const within = (value,work) => scope.run(value,work);
const db = {
  collection:name=>runtime().db.collection(name),
  runTransaction:handler=>runtime().db.runTransaction(handler)
};
const auth = {
  getUser:uid=>runtime().auth.getUser(uid),
  deleteUser:uid=>runtime().auth.deleteUser(uid)
};
const bucket = () => runtime().bucket();
const failure = (code,message) => new (runtime().HttpsError)(code,message);
const FieldPath = {documentId:()=>runtime().FieldPath.documentId()};
const FieldValue = {
  delete:()=>runtime().FieldValue.delete(),
  arrayRemove:value=>runtime().FieldValue.arrayRemove(value)
};
const Timestamp = {
  now:()=>runtime().Timestamp.now(),
  fromMillis:value=>runtime().Timestamp.fromMillis(value)
};
module.exports = {within,db,auth,bucket,FieldPath,FieldValue,Timestamp,failure};
