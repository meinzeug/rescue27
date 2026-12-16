'use strict';
const {onCall} = require('firebase-functions/v2/https');
const {rescue} = require('./service');

exports.rescue = onCall({region:'europe-west3',maxInstances:3,concurrency:8,
  timeoutSeconds:90,memory:'512MiB'},rescue);
