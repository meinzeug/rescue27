'use strict';
// Local interoperability check. Reads only public signed cards and the sealed packet.
process.env.GCLOUD_PROJECT = 'demo-rescue27';
process.env.FIREBASE_CONFIG = JSON.stringify({projectId:'demo-rescue27'});
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099';
const {readCard,readEnvelope} = require('../functions/transport');
const {sender,recipient,packet} = JSON.parse(require('node:fs').readFileSync(0,'utf8'));
readCard(recipient.keyId,recipient.card);
const keyId = readEnvelope({keys:[sender]},{keys:[recipient]},packet,JSON.stringify(packet));
require('node:assert/strict').equal(keyId,recipient.keyId);
