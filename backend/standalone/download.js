'use strict';

const {constants, promises:fs} = require('node:fs');
const {resolve} = require('node:path');
const {createHash} = require('node:crypto');
const {pipeline} = require('node:stream/promises');

const downloads = new Map([
  ['/download/rescue27.apk', ['rescue27.apk', 'application/vnd.android.package-archive']],
  ['/download/rescue27.apk.sha256', ['rescue27.apk.sha256', 'text/plain; charset=utf-8']]
]);

// Only one contiguous byte range is served. Keep the integer parser bounded
// and clamp the end before converting offsets to the file stream's numbers.
function byteRange(header,size) {
  const match = /^bytes=(\d{0,30})-(\d{0,30})$/i.exec(header.trim());
  if (!match || (!match[1] && !match[2]) || size===0n) return null;
  let start, end=size-1n;
  if (!match[1]) {
    const suffix=BigInt(match[2]);
    start=suffix>=size ? 0n : size-suffix;
  } else {
    start=BigInt(match[1]);
    if (match[2] && BigInt(match[2])<end) end=BigInt(match[2]);
  }
  if (start>end) return null;
  return {start:Number(start),end:Number(end)};
}

async function serveDownload(req,res,url,downloadDir) {
  const entry=downloads.get(url);
  const empty=(status,extra={})=>{
    res.writeHead(status,{'Content-Length':0,...extra});
    res.end();
  };
  res.setHeader('Cache-Control','no-cache');
  res.setHeader('X-Content-Type-Options','nosniff');
  if (!entry || !downloadDir || typeof downloadDir!=='string') return empty(404);
  if (req.method!=='GET' && req.method!=='HEAD') return empty(405,{Allow:'GET, HEAD'});
  const [name,mime]=entry;
  const filename=resolve(downloadDir,name);
  let file;
  try {
    // O_NOFOLLOW closes the lstat/open race. O_NONBLOCK prevents waiting on
    // a FIFO. Check the actual opened file, then stream that same descriptor.
    file=await fs.open(filename,constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    const stat=await file.stat({bigint:true});
    if (!stat.isFile() || stat.size>BigInt(Number.MAX_SAFE_INTEGER)) return empty(404);
    const actual=process.platform==='linux' ? await fs.readlink('/proc/self/fd/'+file.fd) : await fs.realpath(filename);
    if (actual!==filename) return empty(404);

    // Inode and nanosecond metadata identify a release even when its size is
    // unchanged. This validator is separate from the published SHA-256 file.
    const tag='"'+createHash('sha256').update([stat.dev,stat.ino,stat.ctimeNs,stat.mtimeNs,stat.size].join('/')).digest('base64url')+'"';
    res.setHeader('ETag',tag);
    res.setHeader('Accept-Ranges','bytes');
    const validators=req.headers['if-none-match']?.split(',') || [];
    if (validators.some(v=>v.trim()==='*' || v.trim().replace(/^W\//,'')===tag)) {
      res.writeHead(304);
      return res.end();
    }
    let status=200, start=0, end=Number(stat.size)-1;
    const range=req.headers.range;
    const ifRange=req.headers['if-range'];
    // GET alone defines Range. A mismatched If-Range requires the whole
    // updated file instead of combining slices from different app releases.
    if (req.method==='GET' && range && /^bytes\s*=/i.test(range) &&
        (ifRange===undefined || ifRange===tag)) {
      const part=byteRange(range,stat.size);
      if (!part) return empty(416,{'Content-Range':'bytes */'+stat.size});
      ({start,end}=part);
      status=206;
      res.setHeader('Content-Range','bytes '+start+'-'+end+'/'+stat.size);
    }
    res.writeHead(status,{'Content-Type':mime,'Content-Length':end-start+1,
      'Content-Disposition':'attachment; filename="'+name+'"'});
    if (req.method==='HEAD' || end<start) return res.end();
    await pipeline(file.createReadStream({start,end,autoClose:false}),res);
  } catch (error) {
    if (res.destroyed) return;
    if (res.headersSent) return res.destroy();
    return empty(['ENOENT','ENOTDIR','ELOOP','EACCES','EPERM','ENXIO'].includes(error.code) ? 404 : 500);
  } finally {
    await file?.close().catch(()=>{});
  }
}

module.exports={serveDownload};
