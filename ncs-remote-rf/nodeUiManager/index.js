import express from 'express';
import http from 'http';
import { Server } from 'socket.io';
import { createClient } from 'redis';
import { exec, execFile } from 'child_process';
import bodyParser from 'body-parser';
import pino from 'pino';
import { promises as fsl } from 'fs';
import fs from 'fs';
import path from 'path';
import fastGlob from 'fast-glob';
import dayjs from 'dayjs';
import pinoMultiStream from 'pino-multi-stream';
import { fileURLToPath } from 'url';
import multer from 'multer';
import stream from 'stream';
import dotenv from 'dotenv';
dotenv.config();

process.env.NODE_TLS_REJECT_UNAUTHORIZED = "0";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const LOG_DIR = path.join(__dirname, 'logs');
// Create the logs folder if it is missing, otherwise the write stream below
// throws on startup.
fs.mkdirSync(LOG_DIR, { recursive: true });

const app = express();
const server = http.createServer(app);
const io = new Server(server);

// Configure storage
const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    if (file.fieldname === 'image') {
      cb(null, 'static/img/');
    } else if (file.fieldname === 'voice') {
      cb(null, 'static/voice/');
    }
  },
  filename: (req, file, cb) => {
    cb(null, file.originalname);
  }
});

// Set up multer for file uploads
const upload = multer({ storage });

// A log stream that starts a new file automatically when the date changes.
// The old code picked the filename once at startup, so a Pi left running for
// weeks wrote every day's calls into one file named after the boot date -
// which made "delete last week's logs" impossible to do safely.
class DailyRotatingStream extends stream.Writable {
  constructor(dir) {
    super();
    this.dir = dir;
    this.currentDate = null;
    this.fileStream = null;
  }
  _currentStream() {
    const today = dayjs().format('YYYY-MM-DD');
    if (this.currentDate !== today) {
      if (this.fileStream) this.fileStream.end();
      this.currentDate = today;
      this.fileStream = fs.createWriteStream(
        path.join(this.dir, `${today}.log`), { flags: 'a' });
    }
    return this.fileStream;
  }
  // Drop the handle to the file currently being written, so the NEXT log
  // line creates it again from scratch. Needed after "Reset All Report
  // Data" (Settings > Options): once today's file has been unlinked, the
  // old handle still points at the deleted file, and every call logged for
  // the rest of the day would be written into it and silently lost.
  reset() {
    if (this.fileStream) {
      try { this.fileStream.end(); } catch (e) { /* already closed */ }
    }
    this.fileStream = null;
    this.currentDate = null;
  }
  _write(chunk, enc, cb) {
    try { this._currentStream().write(chunk, enc, cb); }
    catch (e) { cb(e); }
  }
}

// Kept in a variable (rather than built inline in the array below) so that
// deleteAllLogs() can call logStream.reset() after wiping the log folder.
const logStream = new DailyRotatingStream(LOG_DIR);

const streams = [
  { stream: process.stdout },
  { stream: logStream }
];

const logger = pino({
  level: 'info',
  timestamp: pino.stdTimeFunctions.isoTime
}, pinoMultiStream.multistream(streams));



// =====================================================================
// 3-MONTH ROLLING RETENTION
//
// Data is kept for a rolling LOG_PERIOD_DAYS window ending today. Every
// day, the oldest day's log file is deleted and the newest day's file is
// added, so the available range always slides forward and never resets to
// zero. There is no stored "period start" any more - the window is always
// computed relative to the current date.
// =====================================================================
const LOG_PERIOD_DAYS = 90;          // rolling 90-day window

// How far the report may reach back: LOG_PERIOD_DAYS-1 days before today,
// so "today" counts as one of the LOG_PERIOD_DAYS days.
function reportOldestAllowed() {
  return dayjs().subtract(LOG_PERIOD_DAYS - 1, 'day').startOf('day');
}

// Hard ceiling on how much log data one report request may load.
// Without this, asking for a wide date range reads every matching file into
// memory at once and the Pi runs out of RAM (measured: a 132 MB read killed
// node with "JavaScript heap out of memory"). Requests over this limit are
// refused with a clear message instead of taking the system down.
//
// This matters more now that the Report Dashboard offers a From/To range:
// the report page lets an admin ask for the whole 90 days in one click, and
// this is what keeps that from bringing the system down. The refusal is a
// clean 413 with a message the page shows in its warning bar.
const MAX_REPORT_BYTES = 60 * 1024 * 1024;   // 60 MB of raw log per request

function clampReportRange(startDate, endDate) {
  // Only the rolling LOG_PERIOD_DAYS window is available.
  const oldestAllowed = reportOldestAllowed();
  const newestAllowed = dayjs().endOf('day');

  // Careful: dayjs(undefined) returns the CURRENT time and reports itself as
  // valid, so a missing date has to be caught before parsing - otherwise the
  // report silently shrinks to today only.
  const parse = (v) => (v === undefined || v === null || String(v).trim() === '')
    ? null : dayjs(v);

  let start = parse(startDate);
  let end   = parse(endDate);
  if (!start || !start.isValid()) start = oldestAllowed;
  if (!end   || !end.isValid())   end   = newestAllowed;

  start = start.startOf('day');
  end   = end.endOf('day');

  let clamped = false;
  if (start.isBefore(oldestAllowed)) { start = oldestAllowed; clamped = true; }
  if (end.isAfter(newestAllowed))    { end   = newestAllowed; clamped = true; }
  if (end.isBefore(start)) {            // dates entered backwards
    start = oldestAllowed; end = newestAllowed; clamped = true;
  }
  return { start, end, clamped };
}

async function getLogsByDateRange(startDate, endDate) {
  const { start, end, clamped } = clampReportRange(startDate, endDate);
  if (clamped) {
    logger.info(`[report] range limited to ${start.format('YYYY-MM-DD')} .. ${end.format('YYYY-MM-DD')}`);
  }

  const files = await fastGlob(`${LOG_DIR}/*.log`);
  const relevantFiles = files.filter(file => {
    const fileDate = dayjs(path.basename(file, '.log'));
    return fileDate.isValid() &&
           !fileDate.isBefore(start.startOf('day')) &&
           !fileDate.isAfter(end);
  });

  // Refuse the request rather than run out of memory.
  let totalBytes = 0;
  for (const file of relevantFiles) {
    try { totalBytes += (await fsl.stat(file)).size; } catch { /* file vanished */ }
  }
  if (totalBytes > MAX_REPORT_BYTES) {
    const err = new Error(
      `That range holds ${(totalBytes / 1048576).toFixed(0)} MB of logs, which is too much to open at once. ` +
      `Please choose a shorter period.`);
    err.code = 'REPORT_TOO_LARGE';
    err.bytes = totalBytes;
    err.days = relevantFiles.length;
    logger.warn(`[report] refused ${relevantFiles.length} day(s) = ${(totalBytes/1048576).toFixed(0)} MB`);
    throw err;
  }

  let logs = [];
  for (const file of relevantFiles.sort()) {
    try {
      const data = await fsl.readFile(file, 'utf8');
      // Parse line by line. The old code mapped JSON.parse over every line at
      // once, so a single half-written line (power cut mid-write) threw and
      // killed the whole report.
      for (const line of data.split('\n')) {
        if (!line.trim()) continue;
        try { logs.push(JSON.parse(line)); }
        catch { /* skip a corrupted line, keep the rest of the report */ }
      }
    } catch (err) {
      logger.error(`[report] error reading ${file}: ${err.message}`);
    }
  }

  return logs;
}

// Rolling deletion: keeps the most recent `keepDays` days of logs and
// deletes everything older, one day at a time. Called automatically every
// day from runDailyCleanup() (with keepDays = LOG_PERIOD_DAYS) so the
// window always slides forward. Also used by the manual DELETE /logs?days=N
// route, which lets an admin shrink the window on demand.
async function deleteOldLogs(keepDays) {
  const cutoffDate = dayjs().startOf('day').subtract(Math.max(0, keepDays - 1), 'day');
  const files = await fastGlob(`${LOG_DIR}/*.log`);
  const deletedFiles = [];

  for (const file of files) {
    const fileDate = dayjs(path.basename(file, '.log'));
    if (!fileDate.isValid()) continue;      // skip files that aren't dated
    if (fileDate.isBefore(cutoffDate)) {
      try {
        // fsl.unlink, not fs.unlink. The old code awaited the callback-style
        // fs.unlink, which threw "cb argument must be of type function" every
        // time - so no log file was ever actually deleted.
        await fsl.unlink(file);
        deletedFiles.push(file);
      } catch (err) {
        logger.error(`[cleanup] could not delete ${file}: ${err.message}`);
      }
    }
  }

  return deletedFiles;
}

// =====================================================================
// RESET ALL REPORT DATA
//
// Erases EVERY day's call log data behind the Report Dashboard
// (Settings > Options > "Reset All Report Data"). One admin action, no
// date involved - the whole rolling LOG_PERIOD_DAYS history goes.
//
// This is manual and explicit; it is completely separate from
// deleteOldLogs()/runDailyCleanup(), which only ever trim days that have
// already fallen out of the rolling window.
//
// Note the logStream.reset() at the end: today's file is normally open for
// writing, and on Linux unlinking it does NOT stop the old handle - without
// the reset, every call logged for the rest of the day would be written
// into a deleted file and lost.
// =====================================================================
async function deleteAllLogs() {
  const files = await fastGlob(`${LOG_DIR}/*.log`);
  const deleted = [];
  const failed = [];

  for (const file of files) {
    try {
      await fsl.unlink(file);
      deleted.push(path.basename(file));
    } catch (err) {
      if (err.code === 'ENOENT') continue;      // vanished under us - fine
      failed.push(path.basename(file));
      logger.error(`[logs] could not delete ${file}: ${err.message}`);
    }
  }

  // Start a fresh file for today on the next log line.
  logStream.reset();

  return { deleted, failed };
}

// ==============================
// 🔒 Dual-User Basic Auth System
// ==============================
import url from 'url';

const USERS = {
  admin: process.env.ADMIN_PASS,
  user: process.env.USER_PASS
};

// Whitelist of public routes (glob-style)
const publicPatterns = [
  '/', '/index.html',
  '/css/*', '/js/*', '/img/*', '/voice/*',
  '/public/*', '/assets/*',
  '/socket.io/*', '/options',
  // Tablet display (static/tablet.html): same board as the main display,
  // with a RESET button on each call. Open it with no login.
  '/tablet*',
  // RF remote bridge (remote/remote_to_backend.py) calls these without a login.
  '/beds*',
  '/call*', '/reset*', '/extra*', '/emergency*',
  // Nurse Head Dashboard. Remove this line if you would rather the nurse
  // head screen ask for the admin/user login before it opens.
  '/nursehead*',
  '/reboot', '*.jpg', '*.png'
];

function globToRegex(pattern) {
  if (pattern === '/') return /^\/$/;
  const escaped = pattern.replace(/[-/\\^$+?.()|[\]{}]/g, '\\$&');
  const regexStr = '^' + escaped.replace(/\*/g, '.*') + '$';
  return new RegExp(regexStr);
}

const publicRegexes = publicPatterns.map(globToRegex);

function isPublicPath(pathname) {
  return publicRegexes.some(re => re.test(pathname));
}

function selectiveAuth(req, res, next) {
  const pathname = req.path || url.parse(req.originalUrl || req.url).pathname || '/';
  if (isPublicPath(pathname)) return next(); // skip public routes

  const auth = req.headers.authorization;
  if (!auth) {
    res.setHeader('WWW-Authenticate', 'Basic realm="Protected Area"');
    return res.status(401).send('Authentication required.');
  }

  const [scheme, encoded] = auth.split(' ');
  if (scheme !== 'Basic' || !encoded) {
    return res.status(400).send('Malformed Authorization header');
  }

  let decoded;
  try {
    decoded = Buffer.from(encoded, 'base64').toString();
  } catch {
    return res.status(400).send('Invalid base64 credentials');
  }

  const idx = decoded.indexOf(':');
  if (idx === -1) return res.status(400).send('Bad Authorization format');

  const user = decoded.slice(0, idx);
  const pass = decoded.slice(idx + 1);

  if (!USERS[user] || USERS[user] !== pass) {
    res.setHeader('WWW-Authenticate', 'Basic realm="Protected Area"');
    return res.status(401).send('Invalid credentials.');
  }

  // Save role for downstream routes
  req.userRole = user === 'admin' ? 'admin' : 'user';
  return next();
}

app.use(selectiveAuth);

app.use(express.static('static'));

app.get('/settings', (req, res) => {
  res.sendFile(path.join(__dirname, 'static', 'settings.html'));
});

// Tablet display (static/tablet.html) - public, no login
app.get('/tablet', (req, res) => {
  res.sendFile(path.join(__dirname, 'static', 'tablet.html'));
});

// Head Nurse board (static/head.html). Public, like the display.
app.get('/nursehead', (req, res) => {
  res.sendFile(path.join(__dirname, 'static', 'head.html'));
});

let settings = [
  {"device":"01","room":"3101","status":0,"section":""},
  {"device":"02","room":"3102","status":0,"section":""},
  {"device":"03","room":"3103","status":0,"section":""},
  {"device":"04","room":"3104","status":0,"section":""},
  {"device":"05","room":"3105","status":0,"section":""},
  {"device":"06","room":"3106","status":0,"section":""},
  {"device":"07","room":"3107","status":0,"section":""},
  {"device":"08","room":"3108","status":0,"section":""},
  {"device":"09","room":"3109","status":0,"section":""},
  {"device":"10","room":"3110","status":0,"section":""},
  {"device":"11","room":"3111","status":0,"section":""},
  {"device":"12","room":"3112","status":0,"section":""},
  {"device":"13","room":"3113","status":0,"section":""},
  {"device":"14","room":"3114","status":0,"section":""},
  {"device":"15","room":"3115","status":0,"section":""},
  {"device":"16","room":"3116","status":0,"section":""},
  {"device":"17","room":"3117","status":0,"section":""},
  {"device":"18","room":"3118","status":0,"section":""},
  {"device":"19","room":"3119","status":0,"section":""},
  {"device":"20","room":"3120","status":0,"section":""},
  {"device":"21","room":"3121","status":0,"section":""},
  {"device":"22","room":"3122","status":0,"section":""},
  {"device":"23","room":"3123","status":0,"section":""},
  {"device":"24","room":"3124","status":0,"section":""},
  {"device":"25","room":"3125","status":0,"section":""},
  {"device":"26","room":"3126","status":0,"section":""},
  {"device":"27","room":"3127","status":0,"section":""},
  {"device":"28","room":"3128","status":0,"section":""},
  {"device":"29","room":"3129","status":0,"section":""},
  {"device":"30","room":"3130","status":0,"section":""},
  {"device":"31","room":"3131","status":0,"section":""},
  {"device":"32","room":"3132","status":0,"section":""}
];

let options = {
  "topBarBackground":"#f0f0f0",
  "topBarTextColor":"#000000",
  "bottomBarBackground":"#f0f0f0",
  "bottomBarTextColor":"#000000",
  "title":"Nurse Calling System, Aster 1st floor",
  "topLogo":"aster.png",
  "bottomLogo":"digi-logo.png",
  "nurseCallColor":"#ff5a5a",
  "emergencyColor":"#007bff",
  "delayTime":1,
  "dynamic":true,
  "unitName":"Bed",
  "sectionName":"Room",
  "sectionAnnounce":false,
  "unitAudio":"bed.wav",
  "sectionAudio":"room.wav",
  "emergencyAudio":"emergency.wav",
  "emergencyText":"Emergency",
  "unitText":"Bed",
  "sectionText":"Room",
  "extraText":"Toilet",
  "extraAudio":"toilet.wav",
  "nurseCallIcon":"NU1.png",
  "extraIcon":"T.png",
  "emergencyIcon":"EM.png",
  "emergencyBypass":false,

  // ---- Nurse Head Dashboard ----
  // A call has to stay open (not reset) for this many minutes before it
  // appears on the Nurse Head Dashboard. Calls answered sooner never show
  // up there at all. 0 = show every call immediately.
  "escalationTime":2,
  // A call already on the dashboard is flagged "NOT RESET" once it has been
  // open this long. Keep it larger than escalationTime: the first number
  // decides when the call is SHOWN, this one when it is marked overdue.
  "notResetTime":5,
  // Emergency calls skip the wait above and appear straight away.
  "escalationEmergencyNow":true
};

const redisClient = createClient({
  url: 'redis://localhost:6379'
});

redisClient.on('error', (err) => {
  logger.error('redis', err);
});

/* ---------------------------
   Helper: Redis & TAT / callCount logic
   --------------------------- */
async function ensureRedisVars() {
  // initialize TAT and callCount if they don't exist (NX)
  await redisClient.set('TAT', '0', { NX: true });
  await redisClient.set('callCount', '0', { NX: true });

  // keep a month marker so we can reset callCount once per month
  const currentMonth = dayjs().format('YYYY-MM');
  await redisClient.set('callCountResetMonth', currentMonth, { NX: true });
}

async function incrementCallCount() {
  // If the month changed since last reset, reset count to 0 and update the month marker.
  const currentMonth = dayjs().format('YYYY-MM');
  const storedMonth = await redisClient.get('callCountResetMonth');
  if (storedMonth !== currentMonth) {
    await redisClient.set('callCount', '0');
    await redisClient.set('callCountResetMonth', currentMonth);
  }
  await redisClient.incr('callCount');
}

async function setCallStart(device) {
  // store call start timestamp in seconds
  const ts = Math.floor(Date.now() / 1000);
  await redisClient.set(`callStart:${device}`, String(ts));
}

// Reads the stored call-start timestamps for the beds that currently have a
// call in progress. Used by GET /beds so the Nurse Head Dashboard can show
// the real waiting time even after a browser refresh. Returns a plain object
// { device: unixSeconds }, and an empty object if Redis is unreachable -
// callers must keep working without it.
async function getActiveCallStarts() {
  const active = settings.filter(b => b.status !== 0);
  if (!active.length) return {};
  try {
    const values = await redisClient.mGet(active.map(b => `callStart:${b.device}`));
    const starts = {};
    active.forEach((b, i) => {
      if (values[i]) starts[b.device] = Number(values[i]);
    });
    return starts;
  } catch (e) {
    logger.error(`[beds] could not read callStart: ${e.message}`);
    return {};
  }
}

async function computeAndUpdateTATOnReset(device) {
  const callStartStr = await redisClient.get(`callStart:${device}`);
  if (!callStartStr) {
    // no start recorded; nothing to update
    return { updated: false };
  }
  const callStart = Number(callStartStr);
  const nowSec = Math.floor(Date.now() / 1000);
  const Tc = Math.max(0, nowSec - callStart); // in seconds
  const prevTAT = parseFloat(await redisClient.get('TAT')) || 0;
  const newTAT = (prevTAT + Tc) / 2;
  await redisClient.set('TAT', String(newTAT));
  await redisClient.del(`callStart:${device}`);
  return { updated: true, Tc, newTAT };
}

async function getTATAndCallCount() {
  const tat = parseFloat(await redisClient.get('TAT')) || 0;
  const cc = parseInt(await redisClient.get('callCount')) || 0;
  return { TAT: tat, callCount: cc };
}

/* ---------------------------
   End Helper
   --------------------------- */


async function loadData() {
  await redisClient.connect();

  // Ensure TAT and callCount exist
  await ensureRedisVars();

  const jsonData = await redisClient.get('data');
  const jsonOptions = await redisClient.get('options');
  if (jsonData) {
    settings = JSON.parse(jsonData);
    if (jsonOptions) {
      options = JSON.parse(jsonOptions);
    }
    logger.info('dataload');
  } else {
    logger.info('dataloaderror');
  }

  // Options saved before the Nurse Head Dashboard existed have no
  // escalation settings, so fill in the defaults rather than leaving them
  // undefined (the dashboard would then fall back to 2 minutes anyway, but
  // the settings page should show the real value).
  if (options.escalationTime === undefined) options.escalationTime = 2;
  if (options.notResetTime === undefined) options.notResetTime = 5;
  if (options.escalationEmergencyNow === undefined) options.escalationEmergencyNow = true;

}

async function saveData() {
  const jsonData = JSON.stringify(settings);
  await redisClient.set('data', jsonData);
  const jsonOptions = JSON.stringify(options);
  await redisClient.set('options', jsonOptions);
  await redisClient.save();
  logger.info('datasave');
}

function resetAll() {
  settings.forEach(item => {
    item.status = 0;
  });
  return true;
}

function reset(device) {
  const found = settings.find(item => item.device === device);
  if (found && found.status != 0) {
    found.status = 0;
    return true;
  }
  return false;
}

function call(device) {
  const found = settings.find(item => item.device === device);
  if (found && found.status === 0) {
    found.status = 1;
    return true;
  }
  return false;
}

// statusCode is the value stored against the bed. The routes below broadcast
// 3 for housekeeping, 4 for pantry and 6 for extra4, but this function used
// to store 2 for all of them - so GET /beds disagreed with what the display
// had been told, and anything re-reading the bed (a calling unit reconnecting,
// for example) showed the wrong call type.
function toilet(device, statusCode) {
  const found = settings.find(item => item.device === device);
  if (found && found.status === 0) {
    found.status = statusCode || 2;
    return true;
  }
  return false;
}

function extra1(device) {
  const found = settings.find(item => item.device === device);
  // The old code did console.log(found.status) here, BEFORE checking that
  // the bed exists. On an unknown device that threw a TypeError and killed
  // the whole server. The debug console.log(settings) also dumped the entire
  // bed list on every toilet call.
  if (!found) {
    logger.warn(`[extra1] unknown device "${device}" - ignoring`);
    return false;
  }
  if (found && found.status === 0) {
    found.status = 2;
    return true;
  }
  return false;
}

function emer(device) {
  const found = settings.find(item => item.device === device);
  // any active call except an emergency itself can escalate. This used
  // to be "< 5", which stopped working for extra4 once it stores 6.
  if (found && found.status > 0 && found.status !== 5) {
    found.status = 5;
    return true;
  }
  return false;
}

app.use(bodyParser.json());
app.use(bodyParser.urlencoded({ extended: true }));

// Helper function to get files from a directory
async function getFilesFromDirectory(directory) {
  try {
    const files = await fsl.readdir(directory);
    const fileStats = await Promise.all(
      files.map(async (file) => ({
        name: file,
        isFile: (await fsl.stat(path.join(directory, file))).isFile(),
      }))
    );
    return fileStats.filter((file) => file.isFile).map((file) => file.name);
  } catch (error) {
    console.error(`Error reading directory ${directory}:`, error);
    return [];
  }
}

// New endpoints
app.get('/getImages', async (req, res) => {
  const imageDirectory = './static/img';
  const images = await getFilesFromDirectory(imageDirectory);
  res.json(images);
});

app.get('/getVoices', async (req, res) => {
  const voiceDirectory = './static/voice';
  const voices = await getFilesFromDirectory(voiceDirectory);
  res.json(voices);
});

app.post('/addImage', upload.single('image'), async (req, res) => {
  if (!req.file) {
    return res.status(400).json({ success: false, message: 'No file uploaded' });
  }

  const tempPath = req.file.path;
  const targetPath = path.join('./static/img', req.file.originalname);

  try {
    await fsl.rename(tempPath, targetPath);
    res.json({ success: true, message: 'Image uploaded successfully' });
  } catch (error) {
    console.error('Error moving uploaded file:', error);
    res.status(500).json({ success: false, message: 'Error uploading image' });
  }
});

app.post('/addVoice', upload.single('voice'), async (req, res) => {
  if (!req.file) {
    return res.status(400).json({ success: false, message: 'No file uploaded' });
  }

  const tempPath = req.file.path;
  const targetPath = path.join('./static/voice', req.file.originalname);

  try {
    await fsl.rename(tempPath, targetPath);
    res.json({ success: true, message: 'Voice file uploaded successfully' });
  } catch (error) {
    console.error('Error moving uploaded file:', error);
    res.status(500).json({ success: false, message: 'Error uploading voice file' });
  }
});

logger.info('Application started');

app.get('/', (req, res) => {
  res.sendFile(__dirname + '/static/index.html');
});

app.get('/options', (req, res) => {
  res.json(options);
});

app.get('/usersettings', (req,res) => {
  if (!['admin', 'user'].includes(req.userRole)) {
    return res.status(403).json({ error: 'Unauthorized' });
  }
  res.sendFile(__dirname + '/static/usersettings.html');
});
// ==========================================
// 🧩 /usersettings - limited settings update
// ==========================================
app.put('/usersettings', async (req, res) => {
  if (!['admin', 'user'].includes(req.userRole)) {
    return res.status(403).json({ error: 'Unauthorized' });
  }

  const allowedKeys = ['delayTime', 'dateTime', 'resetTAT', 'resetTotalCalls', 'readReport'];
  const updates = {};

  for (const key in req.body) {
    if (allowedKeys.includes(key)) updates[key] = req.body[key];
  }

  try {
    // Case 1: Update delayTime
    if ('delayTime' in updates) {
      options.delayTime = updates.delayTime;
      await redisClient.set('options', JSON.stringify(options));
      io.emit('optionsUpdate', options);
    }

    // Case 2: Update system date/time
    if ('dateTime' in updates) {
      const dateObj = new Date(updates.dateTime);
      if (!isNaN(dateObj)) {
        const formatted = `${dateObj.getFullYear()}-${String(dateObj.getMonth() + 1).padStart(2, '0')}-${String(dateObj.getDate()).padStart(2, '0')} ${String(dateObj.getHours()).padStart(2, '0')}:${String(dateObj.getMinutes()).padStart(2, '0')}:${String(dateObj.getSeconds()).padStart(2, '0')}`;
        exec(`sudo date -s "${formatted}"`);
        exec(`sudo hwclock -w`);
      }
    }

    // Case 3: Reset TAT / totalCalls
    if (updates.resetTAT) await redisClient.set('TAT', '0');
    if (updates.resetTotalCalls) await redisClient.set('callCount', '0');

    // Case 4: Read report (logs)
    if (updates.readReport) {
      const logs = await getLogsByDateRange(
        updates.readReport.startDate || dayjs().subtract(1, 'day').format('MM/DD/YYYY'),
        updates.readReport.endDate || dayjs().format('MM/DD/YYYY')
      );
      return res.json({ report: logs });
    }

    res.json({ message: 'User settings updated', updates });
  } catch (err) {
    if (err.code === 'REPORT_TOO_LARGE') {
      return res.status(413).json({ error: err.message, tooLarge: true });
    }
    console.error(err);
    res.status(500).json({ error: 'Failed to update user settings' });
  }
});


// index.js - modify the PUT /options route
app.put('/options', async (req, res) => {
  const { clientTimestamp, ...updatedOptions } = req.body;

  // Step 1: Store the client timestamp if provided
  if (clientTimestamp) {
      updatedOptions.clientTimestamp = clientTimestamp;
      logger.info(`Options updated with client timestamp: ${clientTimestamp}`);

      try {
          const dateObj = new Date(clientTimestamp);

          if (isNaN(dateObj.getTime())) {
              throw new Error('Invalid client timestamp format');
          }

          // Format: YYYY-MM-DD HH:MM:SS (compatible with `date -s`)
          const year = dateObj.getFullYear();
          const month = String(dateObj.getMonth() + 1).padStart(2, '0');
          const day = String(dateObj.getDate()).padStart(2, '0');
          const hours = String(dateObj.getHours()).padStart(2, '0');
          const minutes = String(dateObj.getMinutes()).padStart(2, '0');
          const seconds = String(dateObj.getSeconds()).padStart(2, '0');

          const formattedDateTime = `${year}-${month}-${day} ${hours}:${minutes}:${seconds}`;
          console.log(`sudo date -s "${formattedDateTime}"`)
          // Step 2: Attempt to set system time
          exec(`sudo date -s "${formattedDateTime}"`, (err, stdout, stderr) => {
              if (err) {
                  logger.error(`Failed to update system time: ${stderr}`);
              } else {
                  logger.info(`System time successfully updated to: ${formattedDateTime}`);
              }
          });
          exec(`sudo hwclock -w`, (err, stdout, stderr) => {
            if (err) {
                logger.error(`Failed to update system time: ${stderr}`);
            } else {
                logger.info(`System time successfully updated to: ${formattedDateTime}`);
            }
        });
      } catch (error) {
          logger.error(`Error processing client timestamp: ${error.message}`);
      }
  } else {
      logger.warn('No client timestamp provided.');
  }

  // Step 3: Save updated options
  options = updatedOptions;

  // The settings form posts every field as a string, so "2" would arrive
  // instead of 2. Normalise the Nurse Head Dashboard settings here so
  // everything reading /options gets clean values.
  const escMins = parseFloat(options.escalationTime);
  options.escalationTime = (isFinite(escMins) && escMins >= 0) ? escMins : 2;
  const nrMins = parseFloat(options.notResetTime);
  options.notResetTime = (isFinite(nrMins) && nrMins >= 0) ? nrMins : 5;
  options.escalationEmergencyNow =
    (options.escalationEmergencyNow === true || options.escalationEmergencyNow === 'true');

  await saveData();
  io.emit('optionsUpdate', options);
  res.json({ success: true, message: 'Options updated successfully' });
});

app.get('/reboot', (req, res) => {
  // Schedule reboot command to run after 1 second
  setTimeout(() => {
    exec('sudo reboot', (error) => {
      if (error) {
        console.error(`Reboot error: ${error}`);
      }
    });
  }, 1000);

  // Send HTML response with countdown and redirect
  res.send(`
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Nurse Calling System - Rebooting</title>
  <link href="css/bootstrap.css" rel="stylesheet">
  <link href="css/jquery-ui.css" rel="stylesheet">
  <style>
    body {
      background: linear-gradient(135deg, #1a2a6c, #b21f1f, #1a2a6c);
      height: 100vh;
      display: flex;
      justify-content: center;
      align-items: center;
      overflow: hidden;
      margin: 0;
    }

    .reboot-container {
      background: rgba(255, 255, 255, 0.95);
      border-radius: 20px;
      box-shadow: 0 10px 30px rgba(0, 0, 0, 0.3);
      padding: 2.5rem;
      text-align: center;
      width: 90%;
      max-width: 600px;
      transform: translateY(0);
      animation: float 3s ease-in-out infinite;
    }

    @keyframes float {
      0%, 100% { transform: translateY(0); }
      50% { transform: translateY(-15px); }
    }

    .reboot-icon {
      font-size: 5rem;
      margin-bottom: 1.5rem;
      color: #0d6efd;
      animation: spin 2s linear infinite;
    }

    @keyframes spin {
      100% { transform: rotate(360deg); }
    }

    .progress {
      height: 25px;
      border-radius: 12px;
      margin: 2rem 0;
      box-shadow: inset 0 1px 3px rgba(0, 0, 0, 0.2);
    }

    .progress-bar {
      transition: width 1s linear;
      background: linear-gradient(90deg, #0d6efd, #6610f2);
    }

    .countdown {
      font-size: 1.8rem;
      font-weight: bold;
      color: #333;
      margin-top: 1rem;
      font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
    }

    h1 {
      color: #0d6efd;
      text-shadow: 1px 1px 3px rgba(0, 0, 0, 0.2);
      margin-bottom: 1.5rem;
    }

    .message {
      font-size: 1.2rem;
      color: #555;
      margin-bottom: 2rem;
    }

    @media (max-width: 768px) {
      .reboot-container {
        padding: 1.5rem;
      }
      .reboot-icon {
        font-size: 3.5rem;
      }
      .countdown {
        font-size: 1.5rem;
      }
    }
  </style>
</head>
<body>
  <div class="reboot-container">
    <div class="reboot-icon">
      <i class="bi bi-arrow-repeat"></i>
    </div>
    <h1>SYSTEM REBOOTING</h1>
    <div class="message">
      The nurse calling system is restarting. Please wait while we complete the process.
    </div>

    <div class="progress">
      <div class="progress-bar" role="progressbar" style="width: 0%"></div>
    </div>

    <div class="countdown">Redirecting in <span id="timer">60</span> seconds</div>
  </div>

  <script src="js/jquery.js"></script>
  <script src="js/jquery-ui.js"></script>
  <script src="js/bootstrap.js"></script>
  <script>
    $(document).ready(function() {
      let seconds = 60;
      const timerElement = $('#timer');
      const progressBar = $('.progress-bar');

      // Update countdown every second
      const countdown = setInterval(function() {
        seconds--;
        timerElement.text(seconds);

        // Update progress bar width
        const progressPercentage = 100 - (seconds / 60 * 100);
        progressBar.css('width', progressPercentage + '%');

        // Redirect when countdown finishes
        if (seconds <= 0) {
          clearInterval(countdown);
          window.location.href = '/settings';
        }
      }, 1000);
    });
  </script>
</body>
</html>
  `);
});


// Tells the report pages which dates are actually available. This is a
// rolling window: it always runs from LOG_PERIOD_DAYS-1 days ago through
// today, and slides forward by one day every day - it never jumps back.
//
// The Report Dashboard uses it for BOTH ends of its From/To date range
// (min/max on the two date boxes), and the settings page no longer needs it
// at all now that report data is reset as a whole rather than by date.
app.get('/report/window', (req, res) => {
  const start = reportOldestAllowed();
  const today = dayjs().startOf('day');
  res.json({
    start: start.format('YYYY-MM-DD'),
    end: today.format('YYYY-MM-DD'),
    periodDays: LOG_PERIOD_DAYS
  });
});

// Returns the bed list. For beds with a call in progress, the unix-seconds
// timestamp of when that call started is attached as `callStart` (read from
// the same Redis key setCallStart() writes). The Nurse Head Dashboard uses
// it so its waiting timers survive a page refresh instead of restarting at
// 00:00. Beds with no active call are returned exactly as before, so nothing
// else that reads this route is affected.
app.get('/beds', async (req, res) => {
  const starts = await getActiveCallStarts();
  res.json(settings.map(b => (
    starts[b.device] !== undefined ? { ...b, callStart: starts[b.device] } : b
  )));
});

app.get('/beds/:device', (req, res) => {
  const deviceId = req.params.device;

  try {
    const bed = settings.find(bed => bed.device === deviceId);

    if (bed) {
      res.json(bed);
    } else {
      res.status(404).json({ error: 'Bed not found' });
    }
  } catch (error) {
    console.error('Error retrieving bed:', error);
    res.status(500).json({ error: 'Internal server error' });
  }
});

app.post('/beds', async (req, res) => {
  const newBed = req.body;
  if (!newBed.device || !newBed.room) {
    return res.status(400).json({ success: false, message: 'Device and room are required' });
  }
  newBed.status = 0;
  newBed.section = newBed.section || "";
  settings.push(newBed);
  await saveData();
  resetAll();
  io.emit('bedsUpdate', settings);
  res.json({ success: true, message: 'Bed added successfully' });
});

app.put('/beds/:device', async (req, res) => {
  const device = req.params.device;
  const updatedBed = req.body;
  const index = settings.findIndex(bed => bed.device === device);
  if (index === -1) {
    return res.status(404).json({ success: false, message: 'Bed not found' });
  }
  settings[index] = { ...settings[index], ...updatedBed, device };
  await saveData();
  resetAll();
  io.emit('bedsUpdate', settings);
  res.json({ success: true, message: 'Bed updated successfully' });
});

app.delete('/beds/:device', async (req, res) => {
  const device = req.params.device;
  const index = settings.findIndex(bed => bed.device === device);
  if (index === -1) {
    return res.status(404).json({ success: false, message: 'Bed not found' });
  }
  settings.splice(index, 1);
  await saveData();
  resetAll();
  io.emit('bedsUpdate', settings);
  res.json({ success: true, message: 'Bed removed successfully' });
});

app.put('/mute',async (req, res) => {
  // send socket.io signal.
  io.emit('mute', {});
  res.json({"success":true});
});

app.put('/call/:device', async (req, res) => {
  const device = req.params.device;
  const success = call(device);
  const payload = req.body;

  if (success) {
    const deviceConfig = settings.find(item => item.device === device);
    deviceConfig["alternate"] = false;

    logger.info(`{"type":"call","device":"${device}","bed":"${deviceConfig["room"]}"}`);

    // increment callCount (handles monthly reset marker) and set call start
    await incrementCallCount();
    await setCallStart(device);

    // include TAT & callCount in payload
    const { TAT, callCount } = await getTATAndCallCount();

    // Build emit payload
    const emitPayload = {
      device: device,
      status: 1,
      bed: deviceConfig["room"],
      section: deviceConfig["section"],
      // When the call actually started (unix seconds). The Nurse Head
      // Dashboard uses it to time the wait from the real call moment.
      callStart: Math.floor(Date.now() / 1000),
      TAT,
      callCount
    };

    // Conditionally add battery and rssi
    if (payload && typeof payload === 'object') {
      if (payload.battery !== undefined) {
        emitPayload.battery = payload.battery;
      }
      if (payload.rssi !== undefined) {
        emitPayload.rssi = payload.rssi;
      }
    }

    io.emit('deviceUpdate', emitPayload);

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra1/:device', async (req, res) => {
  const device = req.params.device;
  const success = extra1(device);
  if (success) {
    if(settings.find(item => item.device === device)["toilet"]){
      settings.find(item => item.device === device)["alternate"] = true
    }
    else{
      settings.find(item => item.device === device)["alternate"] = false
    }
    logger.info(`{"type":"extra1","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

    // increment callCount and set call start
    await incrementCallCount();
    await setCallStart(device);

    const { TAT, callCount } = await getTATAndCallCount();

    if(!options.hideExtra1){
      io.emit('deviceUpdate', {
        device: device,
        status: 2,
        bed:settings.find(item => item.device === device)["toilet"]?settings.find(item => item.device === device)["toilet"]:settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        toilet: (settings.find(item => item.device === device)["toilet"]||""),
        callStart: Math.floor(Date.now() / 1000),
        TAT,
        callCount
      });
    }

    res.json({ success: true, message: 'Call successful' });
  } else {
    console.log("extra1 call failure")
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra2/:device', async (req, res) => {
  const device = req.params.device;
  const success = toilet(device, 3);
  if (success) {
    if(settings.find(item => item.device === device)["hKeeping"]){
      settings.find(item => item.device === device)["alternate"] = true
    }
    else{
      settings.find(item => item.device === device)["alternate"] = false
    }
    // settings.find(item => item.device === device)["alternate"] = false
    logger.info(`{"type":"extra2","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

    // increment callCount and set call start
    await incrementCallCount();
    await setCallStart(device);

    const { TAT, callCount } = await getTATAndCallCount();

    if(!options.hideExtra2){
      io.emit('deviceUpdate', {
        device: device,
        status: 3,
        bed: settings.find(item => item.device === device)["hKeeping"]?settings.find(item => item.device === device)["hKeeping"]:settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        callStart: Math.floor(Date.now() / 1000),
        TAT,
        callCount
      });
    }

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra3/:device', async (req, res) => {
  const device = req.params.device;
  const success = toilet(device, 4);
  if (success) {
    if(settings.find(item => item.device === device)["pantry"]){
      settings.find(item => item.device === device)["alternate"] = true
    }
    else{
      settings.find(item => item.device === device)["alternate"] = false
    }
    // settings.find(item => item.device === device)["alternate"] = false
    logger.info(`{"type":"extra3","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

    // increment callCount and set call start
    await incrementCallCount();
    await setCallStart(device);

    const { TAT, callCount } = await getTATAndCallCount();

    if(!options.hideExtra3){
      io.emit('deviceUpdate', {
        device: device,
        status: 4,
        bed: settings.find(item => item.device === device)["pantry"]?settings.find(item => item.device === device)["pantry"]:settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        callStart: Math.floor(Date.now() / 1000),
        TAT,
        callCount
      });
    }

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra4/:device', async (req, res) => {
  const device = req.params.device;
  const success = toilet(device, 6);
  if (success) {
    settings.find(item => item.device === device)["alternate"] = false
    logger.info(`{"type":"extra4","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

    // increment callCount and set call start
    await incrementCallCount();
    await setCallStart(device);

    const { TAT, callCount } = await getTATAndCallCount();

    if(!options.hideExtra3){
      io.emit('deviceUpdate', {
        device: device,
        status: 6,
        bed: settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        callStart: Math.floor(Date.now() / 1000),
        TAT,
        callCount
      });
    }

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/reset/:device', async (req, res) => {
  const device = req.params.device;

  // THIS LINE USED TO CRASH THE ENTIRE SERVER.
  // It was: settings.find(...)["status"] with no check. Resetting a bed that
  // is not in the configuration made find() return undefined, reading
  // ["status"] threw a TypeError, and under Express 4 an async handler that
  // throws takes the whole process down - every screen and every calling
  // unit with it. Now an unknown bed is simply reported as not found.
  const bed = settings.find(item => item.device === device);
  if (!bed) {
    logger.warn(`[reset] unknown device "${device}"`);
    return res.status(404).json({ success: false, message: 'Bed not found' });
  }

  const success = reset(device);

  if (success) {
    // compute and update TAT using actual callStart timestamp
    const tatResult = await computeAndUpdateTATOnReset(device);
    if (tatResult.updated) {
      logger.info(`TAT updated for device ${device}: Tc=${tatResult.Tc}s newTAT=${tatResult.newTAT}s`);
    } else {
      logger.info(`TAT not updated (no callStart) for device ${device}`);
    }

    if(settings.find(item => item.device === device)["alternate"]){
      logger.info(`{"type":"reset","device":"${device}","bed":"${settings.find(item => item.device === device)["toilet"]?settings.find(item => item.device === device)["toilet"]:settings.find(item => item.device === device)["room"]}"}`);

      // include TAT & callCount
      const { TAT, callCount } = await getTATAndCallCount();

      io.emit('deviceUpdate', {
        device: device,
        status: 0,
        bed:settings.find(item => item.device === device)["toilet"]?settings.find(item => item.device === device)["toilet"]:settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        TAT,
        callCount
      });
      io.emit('deviceUpdate', {
        device: device,
        status: 0,
        bed:settings.find(item => item.device === device)["hKeeping"]?settings.find(item => item.device === device)["hKeeping"]:settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        TAT,
        callCount
      });
      io.emit('deviceUpdate', {
        device: device,
        status: 0,
        bed:settings.find(item => item.device === device)["pantry"]?settings.find(item => item.device === device)["pantry"]:settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        TAT,
        callCount
      });
    }
    else{
      logger.info(`{"type":"reset","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

      const { TAT, callCount } = await getTATAndCallCount();

      io.emit('deviceUpdate', {
        device: device,
        status: 0,
        bed: settings.find(item => item.device === device)["room"],
        section: settings.find(item => item.device === device)["section"],
        TAT,
        callCount
      });
    }

    res.json({ success: true, message: 'Reset successful' });
  } else {
    res.status(400).json({ success: false, message: 'Reset failed' });
  }
});

app.put('/emergency/:device', async (req, res) => {
  const device = req.params.device;
  const success = emer(device);
  if (success) {
    var bedNo;
    if(settings.find(item => item.device === device)["alternate"]){
      bedNo = settings.find(item => item.device === device)["toilet"]
    }
    else{
      bedNo = settings.find(item => item.device === device)["room"]
    }
    logger.info(`{"type":"emergency","device":"${device}","bed":"${bedNo}"}`);

    // increment callCount and set call start (emergency counts as a call)
    await incrementCallCount();
    await setCallStart(device);

    const { TAT, callCount } = await getTATAndCallCount();

    io.emit('deviceUpdate', {
      device: device,
      status: 5,
      bed: bedNo,
      section: settings.find(item => item.device === device)["section"],
      callStart: Math.floor(Date.now() / 1000),
      TAT,
      callCount
    });

    res.json({ success: true, message: 'Emergency call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Emergency call failed' });
  }
});

// The Report Dashboard asks for a DATE RANGE: startDate and endDate are two
// different days (they are equal when the user wants a single day). Both are
// required; clampReportRange() inside getLogsByDateRange() keeps the range
// inside the rolling window, fixes a backwards range, and MAX_REPORT_BYTES
// refuses a range too big to load - which comes back as a 413 the report
// page shows in its warning bar rather than an error.
app.get('/logs', async (req, res) => {
  console.log("log function")
  try {
    const { startDate, endDate } = req.query;
    if (!startDate || !endDate) {
      return res.status(400).json({ error: 'Start date and end date are required' });
    }

    const logs = await getLogsByDateRange(startDate, endDate);
    res.json(logs);
  } catch (error) {
    if (error.code === 'REPORT_TOO_LARGE') {
      return res.status(413).json({ error: error.message, tooLarge: true });
    }
    console.log(error);
    res.status(500).json({ error: 'Internal server error' });
  }
});

// Image management routes
app.put('/renameImage/:oldname', (req, res) => {
  const oldPath = path.join('static/img', req.params.oldname);
  const newPath = path.join('static/img', req.body.newName);

  fs.rename(oldPath, newPath, (err) => {
    if (err) {
      return res.status(500).json({ error: 'Error renaming image' });
    }
    res.json({ message: 'Image renamed successfully' });
  });
});

app.delete('/deleteImage/:filename', (req, res) => {
  const filePath = path.join('static/img', req.params.filename);

  fs.unlink(filePath, (err) => {
    if (err) {
      return res.status(500).json({ error: 'Error deleting image' });
    }
    res.json({ message: 'Image deleted successfully' });
  });
});

// Audio management routes
app.put('/renameVoice/:oldname', (req, res) => {
  const oldPath = path.join('static/voice', req.params.oldname);
  const newPath = path.join('static/voice', req.body.newName);

  fs.rename(oldPath, newPath, (err) => {
    if (err) {
      return res.status(500).json({ error: 'Error renaming audio file' });
    }
    res.json({ message: 'Audio file renamed successfully' });
  });
});

app.delete('/deleteVoice/:filename', (req, res) => {
  const filePath = path.join('static/voice', req.params.filename);

  fs.unlink(filePath, (err) => {
    if (err) {
      return res.status(500).json({ error: 'Error deleting audio file' });
    }
    res.json({ message: 'Audio file deleted successfully' });
  });
});

// =====================================================================
// DELETE /logs/all
//
// Wipes ALL report data - used by the "Reset All Report Data" control on
// the Settings > Options tab. Not listed in publicPatterns, so it stays
// behind the admin/user Basic-Auth login exactly like the other /logs
// routes below. Independent of the rolling 90-day window and the daily
// cleanup job: it only ever runs when an admin explicitly asks for it.
//
// Declared BEFORE any '/logs/:something' route so that "all" can never be
// matched as a route parameter.
//
// To make this admin-only, add as the first line of the handler:
//   if (req.userRole !== 'admin') return res.status(403).json({ success: false, message: 'Admin only' });
// =====================================================================
app.delete('/logs/all', async (req, res) => {
  try {
    const { deleted, failed } = await deleteAllLogs();

    logger.info(`[logs] ALL report data reset by hand - ${deleted.length} file(s) removed`);

    if (failed.length) {
      return res.status(500).json({
        success: false,
        message: `Deleted ${deleted.length} day(s), but ${failed.length} file(s) could not be removed. Check the file permissions on the logs folder.`,
        deleted, failed
      });
    }

    res.json({
      success: true,
      message: deleted.length
        ? `All report data deleted (${deleted.length} day${deleted.length === 1 ? '' : 's'} removed).`
        : 'There was no report data to delete.',
      deleted
    });
  } catch (err) {
    logger.error(`[logs] error resetting all report data: ${err.message}`);
    res.status(500).json({ success: false, message: 'Internal server error' });
  }
});

app.delete('/logs', async (req, res) => {
  try {
    const { days } = req.query;
    if (!days || isNaN(days)) {
      return res.status(400).json({ error: 'Valid number of days is required' });
    }

    const deletedFiles = await deleteOldLogs(parseInt(days, 10));
    res.json({ message: 'Old logs deleted successfully', deletedFiles });
  } catch (error) {
    logger.error(error);
    res.status(500).json({ error: 'Internal server error' });
  }
});


// =====================================================================
// AUDIO OUTPUT SWITCHING  (TV / normal 3.5mm speaker / BOTH together)
//
// WHY THE ORIGINAL VERSION ONLY EVER PLAYED ON THE TV
// --------------------------------------------------
// It assumed the Pi always exposes TWO PulseAudio sinks - one with "hdmi"
// in its name and one with "bcm2835/analog" - and that
// `pactl set-default-sink` is enough to move the sound. On most Pi images
// that is not true:
//
//   1. Many images expose ONE sink with TWO PORTS:
//        Name: alsa_output.platform-bcm2835_audio.stereo-fallback
//        Ports:
//          analog-output-headphones: Headphones
//          hdmi-output-0:            HDMI / DisplayPort
//      Both "outputs" are then the SAME sink, so set-default-sink is a
//      no-op and the sound never leaves the TV. The PORT has to be
//      switched with `pactl set-sink-port`.
//
//   2. The 3.5mm jack is very often MUTED or at 0% volume out of the box.
//
//   3. Chromium keeps its audio stream open forever, so streams that are
//      already playing have to be moved AND unmuted.
//
//   4. On a stripped-down image there may be no PulseAudio at all, and the
//      bcm2835 ALSA route control is the only way: numid=3, 1 = jack,
//      2 = HDMI.
//
// AND THE TWO REASONS IT STILL PLAYED ON THE TV AFTER ALL THAT
// ------------------------------------------------------------
//   5. module-stream-restore. PulseAudio remembers, PER APPLICATION, the
//      sink it last used, and applies that to every NEW stream - which
//      overrides the default sink completely. Chromium first played on
//      HDMI at boot, so every announcement was put straight back there no
//      matter what this code set. This is why the Test Sound button (a
//      separate paplay process, with no saved entry) appeared to work
//      while the real call announcements did not. Fixed by
//      disableStreamRestoreDeviceMemory() below, and permanently by
//      putting "restore_device=false" on the module in
//      /etc/pulse/default.pa.
//
//   6. The display page throws away its announcement Audio() elements and
//      builds new ones when it is told the output changed - which happens
//      AFTER this code has finished moving the streams it could see. One
//      move pass therefore missed exactly the streams that mattered.
//      Fixed by moveAllStreamsTo(), which sweeps several times, plus a
//      second sweep from the PUT route once the browsers have caught up.
//
// PLAYING ON BOTH AT ONCE
// -----------------------
// "Both" is not a third port - it is a virtual sink (module-combine-sink)
// that copies every stream to two real sinks. That needs two real sinks to
// exist, so on a case-1 Pi the card is first SPLIT: its profile is turned
// off and one module-alsa-sink is loaded per ALSA device (hw:X,0 = jack,
// hw:X,1 = HDMI). The split is rolled back automatically if either sink
// fails to load, so a failed attempt can never leave the ward silent.
//
// GET /audio-output/debug reports which case your Pi is, and lists the
// modules that have been loaded.
// =====================================================================

// The user that owns the running PulseAudio daemon (check: id -u digitech)
const PA_USER = 'digitech';
const PA_UID  = 1000;

// XDG_RUNTIME_DIR is empty inside this process, so pactl cannot find the
// PulseAudio socket. Set it explicitly on every call.
const PA_ENV = Object.assign({}, process.env, {
  XDG_RUNTIME_DIR:    `/run/user/${PA_UID}`,
  PULSE_RUNTIME_PATH: `/run/user/${PA_UID}/pulse`,
  LC_ALL: 'C'
});

// If this process runs as root it cannot reach digitech's PulseAudio
// socket, so drop to that user first. Never throws.
function runAsPaUser(bin, binArgs, timeout = 5000) {
  return new Promise((resolve) => {
    const asRoot = typeof process.getuid === 'function' && process.getuid() === 0;
    const cmd  = asRoot ? 'sudo' : bin;
    const argv = asRoot
      ? ['-n', '-u', PA_USER, 'env',
         `XDG_RUNTIME_DIR=/run/user/${PA_UID}`,
         `PULSE_RUNTIME_PATH=/run/user/${PA_UID}/pulse`,
         'LC_ALL=C', bin, ...binArgs]
      : binArgs;

    execFile(cmd, argv, { env: PA_ENV, timeout, maxBuffer: 4 * 1024 * 1024 },
      (err, stdout, stderr) => resolve({
        err, stdout: (stdout || '').trim(), stderr: (stderr || '').trim()
      }));
  });
}

const pactl = (args) => runAsPaUser('pactl', args);

// amixer talks to ALSA directly, so it does NOT need the PulseAudio user.
function amixer(args, timeout = 5000) {
  return new Promise((resolve) => {
    execFile('amixer', args, { env: PA_ENV, timeout },
      (err, stdout, stderr) => resolve({
        err, stdout: (stdout || '').trim(), stderr: (stderr || '').trim()
      }));
  });
}

// Names given to the sinks this code creates, so they are easy to spot in
// `pactl list short sinks` and can never be confused with the Pi's own.
const COMBINE_SINK   = 'ncs_both';
const SPLIT_HDMI_SINK   = 'ncs_hdmi';
const SPLIT_ANALOG_SINK = 'ncs_analog';

// Module ids of everything we loaded, so it can be unloaded again.
let combineModuleId = null;
let splitModuleIds  = [];
let splitPrevProfile = null;   // { card, profile } to roll back to

// --- parse `pactl list sinks` ----------------------------------------
// We need the PORTS, not just the sink names - see reason 1 above.
function parseSinkList(text) {
  return text.split(/^Sink #/m).slice(1).map(block => {
    const name        = (/^\s*Name:\s*(.+)$/m.exec(block)        || [])[1] || '';
    const description = (/^\s*Description:\s*(.+)$/m.exec(block) || [])[1] || '';
    const cardIdx     = (/^\s*Card:\s*(\d+)/m.exec(block)        || [])[1] || null;
    const mute        = /^\s*Mute:\s*yes/m.test(block);
    const activePort  = (/^\s*Active Port:\s*(.+)$/m.exec(block) || [])[1] || null;

    const ports = [];
    let inPorts = false, portIndent = 0;
    for (const line of block.split('\n')) {
      if (/^\s*Ports:\s*$/.test(line)) {
        inPorts = true;
        portIndent = (/^\s*/.exec(line))[0].length;
        continue;
      }
      if (!inPorts) continue;
      const indent = (/^\s*/.exec(line))[0].length;
      if (!line.trim() || indent <= portIndent) { inPorts = false; continue; }
      const m = /^\s+([\w.\-]+):\s*(.+?)\s*\((.*)\)\s*$/.exec(line);
      // "not available" means nothing is plugged into that port.
      // "availability unknown" is normal on the Pi and counts as usable.
      if (m) ports.push({ name: m[1], description: m[2],
                          available: !/not available/i.test(m[3]) });
    }
    return { name: name.trim(), description: description.trim(),
             card: cardIdx, mute, activePort, ports };
  }).filter(s => s.name);
}

// Streams we are allowed to move. The combine sink feeds its two slaves
// through sink-inputs of its own, and those must NEVER be moved onto the
// combine sink itself - that is an audio feedback loop that locks up
// PulseAudio. Its streams have no Client, so that is the filter.
async function listMovableSinkInputs() {
  const r = await pactl(['list', 'sink-inputs']);
  if (r.err || !r.stdout) return [];
  return r.stdout.split(/^Sink Input #/m).slice(1).map(block => {
    const id = (/^\s*(\d+)/.exec(block) || [])[1];
    const driver = (/^\s*Driver:\s*(.+)$/m.exec(block) || [])[1] || '';
    const hasClient = /^\s*Client:\s*\d+/m.test(block);
    return { id, driver, hasClient };
  }).filter(x => x.id && x.hasClient && !/combine/i.test(x.driver))
    .map(x => x.id);
}

// ---------------------------------------------------------------------
// FIX 1 of 2 for "the speaker button does nothing".
//
// PulseAudio remembers, per application, which sink it last played on
// (module-stream-restore) and forces every NEW stream back onto it,
// ignoring the default sink completely. Chromium therefore stays pinned to
// whichever output it first played on at boot - which is why the Test Sound
// button (a separate paplay process) moves to the speaker but the call
// announcements never do. Reload the module with device memory off so new
// streams follow the default sink instead.
//
// PulseAudio restarts with the desktop session, so this is undone on every
// boot - which is why it is ALSO set permanently in /etc/pulse/default.pa:
//     load-module module-stream-restore restore_device=false
// ---------------------------------------------------------------------
async function disableStreamRestoreDeviceMemory() {
  const mods = await pactl(['list', 'short', 'modules']);
  if (mods.err) return;
  const line = mods.stdout.split('\n').find(l => /module-stream-restore/.test(l));
  if (!line) return;
  if (/restore_device=false/.test(line)) return;        // already done
  const id = line.split('\t')[0];
  await pactl(['unload-module', id]);
  const r = await pactl(['load-module', 'module-stream-restore', 'restore_device=false']);
  if (r.err) logger.error(`[audio] could not disable stream-restore device memory: ${r.stderr || r.err.message}`);
  else       logger.info('[audio] stream-restore device memory disabled');
}

// ---------------------------------------------------------------------
// FIX 2 of 2.
//
// The display page throws away its announcement Audio() elements and builds
// new ones when it receives 'audioOutputChanged', and those new streams
// appear a moment AFTER a single move pass has finished - so anything that
// arrives late stays on the old output. Sweep repeatedly over ~1.5s instead
// of moving once.
// ---------------------------------------------------------------------
async function moveAllStreamsTo(sinkName, passes = 4, gapMs = 400) {
  let moved = 0;
  for (let i = 0; i < passes; i++) {
    for (const id of await listMovableSinkInputs()) {
      await pactl(['move-sink-input', id, sinkName]);
      await pactl(['set-sink-input-mute', id, '0']);
      moved++;
    }
    if (i < passes - 1) await new Promise(r => setTimeout(r, gapMs));
  }
  logger.info(`[audio] stream sweep done (${moved} move(s)) -> ${sinkName}`);
}

// This Pi's HDMI sink is called "...digital-stereo" - no "hdmi" and no
// "iec958" anywhere in the name. Without "digital" here, detectAudioSinks()
// does not recognise it and falls through to the "first sink is probably
// the TV" guess at the bottom of the function, which is fragile.
const isHdmi   = (s) => /hdmi|iec958|digital/i.test(s);
const isAnalog = (s) => /analog|headphone|jack|3\.5/i.test(s);

// AUDIO_ROUTES.tv / .speaker are { sink, port } - port may be null.
// AUDIO_MODE says HOW this particular Pi switches:
//   'sinks' = two separate sound devices  -> change the default sink
//   'ports' = one device, two outputs     -> change the sink PORT
//   'alsa'  = no PulseAudio               -> amixer numid=3 (1=jack, 2=HDMI)
let AUDIO_ROUTES = { tv: null, speaker: null };
let AUDIO_MODE = 'none';
const AUDIO_LABELS = {
  tv: 'TV Speaker (HDMI)',
  speaker: 'Normal Speaker (3.5mm)',
  both: 'TV + Speaker together'
};

// Outputs are auto-detected rather than hardcoded, so this works on any Pi
// model without you having to look the names up.
async function detectAudioSinks() {
  const listed = await pactl(['list', 'sinks']);

  if (listed.err || !listed.stdout) {
    // No PulseAudio. Fall back to the bcm2835 ALSA route control.
    const ctrl = await amixer(['-c', '0', 'controls']);
    if (!ctrl.err && /numid=3[,\s]/.test(ctrl.stdout)) {
      AUDIO_MODE = 'alsa';
      AUDIO_ROUTES = { tv: { alsa: 2 }, speaker: { alsa: 1 } };
      logger.warn('[audio] PulseAudio not reachable - using ALSA route control (numid=3)');
    } else {
      AUDIO_MODE = 'none';
      AUDIO_ROUTES = { tv: null, speaker: null };
      logger.error(`[audio] no sinks, no ALSA route: ${listed.stderr || (listed.err && listed.err.message)}`);
    }
    return AUDIO_ROUTES;
  }

  // The combine sink is our own virtual device - it is never one of the
  // two real outputs, so it is kept out of the detection entirely.
  const sinks = parseSinkList(listed.stdout).filter(s => s.name !== COMBINE_SINK);
  let tv = null, speaker = null;

  // Case 1: two genuinely separate sinks (Pi 4 / vc4-hdmi images, and also
  // what we end up with after a successful split)
  const hdmiSink = sinks.find(s => isHdmi(s.name) || isHdmi(s.description));
  const analogSink = sinks.find(s =>
    !isHdmi(s.name) && !isHdmi(s.description) &&
    (isAnalog(s.name) || isAnalog(s.description) ||
     /bcm2835|built-in|headphones/i.test(s.name + ' ' + s.description)));

  if (hdmiSink) {
    const p = hdmiSink.ports.find(p => isHdmi(p.name));
    tv = { sink: hdmiSink.name, port: p ? p.name : null, card: hdmiSink.card };
  }
  if (analogSink) {
    const p = analogSink.ports.find(p => isAnalog(p.name));
    speaker = { sink: analogSink.name, port: p ? p.name : null, card: analogSink.card };
  }

  // Case 2: ONE sink carrying both an HDMI port and an analog port. This
  // is the common layout, and the one the original code could not handle.
  if (!tv || !speaker) {
    for (const s of sinks) {
      const hp = s.ports.find(p => isHdmi(p.name));
      const ap = s.ports.find(p => isAnalog(p.name));
      if (!tv && hp)      tv      = { sink: s.name, port: hp.name, card: s.card };
      if (!speaker && ap) speaker = { sink: s.name, port: ap.name, card: s.card };
    }
  }

  // Case 3: exactly two sinks, neither named helpfully - assume the first
  // is HDMI (the Pi's boot default) and the second is the jack.
  if ((!tv || !speaker) && sinks.length === 2) {
    if (!tv)      tv      = { sink: sinks[0].name, port: null, card: sinks[0].card };
    if (!speaker) speaker = { sink: sinks[1].name, port: null, card: sinks[1].card };
  }

  AUDIO_ROUTES = { tv, speaker };
  AUDIO_MODE = (tv && speaker) ? (tv.sink === speaker.sink ? 'ports' : 'sinks')
                               : ((tv || speaker) ? 'sinks' : 'none');

  logger.info(`[audio] mode=${AUDIO_MODE} tv=${tv ? tv.sink + (tv.port ? ':' + tv.port : '') : 'none'} speaker=${speaker ? speaker.sink + (speaker.port ? ':' + speaker.port : '') : 'none'}`);
  return AUDIO_ROUTES;
}

async function sinksReady() {
  if (AUDIO_MODE === 'none') await detectAudioSinks();
  return AUDIO_ROUTES;
}

// =====================================================================
// SPLITTING ONE CARD INTO TWO SINKS  (needed for "both" on a case-1 Pi)
//
// The card is holding both outputs through one profile, so PulseAudio can
// only reach one of them at a time. Turning the card profile off and
// loading one module-alsa-sink per ALSA device gives two independent
// sinks that CAN be fed at the same time.
//
// Every failure path rolls the card profile back, because a Pi left with
// its profile off and no sinks loaded would have no audio at all.
// =====================================================================

// `aplay -l` lines look like:
//   card 0: ALSA [bcm2835 ALSA], device 0: bcm2835 ALSA [bcm2835 ALSA]
//   card 0: ALSA [bcm2835 ALSA], device 1: bcm2835 IEC958/HDMI [...]
function parseAplayDevices(text) {
  const out = [];
  for (const line of text.split('\n')) {
    const m = /^card (\d+):\s*([^\[]+)\[([^\]]*)\],\s*device (\d+):\s*(.+)$/.exec(line.trim());
    if (!m) continue;
    const label = `${m[2]} ${m[3]} ${m[5]}`;
    out.push({ card: Number(m[1]), device: Number(m[4]), label,
               hdmi: isHdmi(label) });
  }
  return out;
}

// Which pactl card name owns the sink we are using.
async function cardNameForIndex(idx) {
  if (idx === null || idx === undefined) return null;
  const r = await pactl(['list', 'short', 'cards']);
  if (r.err) return null;
  const line = r.stdout.split('\n').find(l => l.split('\t')[0] === String(idx));
  return line ? line.split('\t')[1] : null;
}

async function activeProfileForCard(cardName) {
  const r = await pactl(['list', 'cards']);
  if (r.err) return null;
  for (const block of r.stdout.split(/^Card #/m).slice(1)) {
    const name = (/^\s*Name:\s*(.+)$/m.exec(block) || [])[1];
    if (name && name.trim() === cardName) {
      const p = (/^\s*Active Profile:\s*(.+)$/m.exec(block) || [])[1];
      return p ? p.trim() : null;
    }
  }
  return null;
}

async function unloadSplit() {
  for (const id of splitModuleIds) {
    await pactl(['unload-module', String(id)]);
  }
  splitModuleIds = [];
  if (splitPrevProfile) {
    await pactl(['set-card-profile', splitPrevProfile.card, splitPrevProfile.profile]);
    splitPrevProfile = null;
  }
}

async function splitCardIntoTwoSinks() {
  const listing = await runAsPaUser('aplay', ['-l'], 5000);
  if (listing.err || !listing.stdout) {
    return { ok: false, error: 'Could not list ALSA devices (aplay -l failed), so the two outputs cannot be separated.' };
  }
  const devices = parseAplayDevices(listing.stdout);
  const hdmiDev   = devices.find(d => d.hdmi);
  const analogDev = devices.find(d => !d.hdmi);
  if (!hdmiDev || !analogDev) {
    return { ok: false, error: 'This Pi only exposes one ALSA output device, so TV and speaker cannot play at the same time.' };
  }

  // Release the card so the two sinks below can claim its devices.
  const cardIdx  = (AUDIO_ROUTES.tv && AUDIO_ROUTES.tv.card) || null;
  const cardName = await cardNameForIndex(cardIdx);
  if (cardName) {
    const prev = await activeProfileForCard(cardName);
    const off = await pactl(['set-card-profile', cardName, 'off']);
    if (off.err) {
      return { ok: false, error: `Could not release the sound card: ${off.stderr || off.err.message}` };
    }
    splitPrevProfile = { card: cardName, profile: prev || 'off' };
  }

  const loaded = [];
  const load = async (sinkName, dev, description) => {
    const r = await pactl(['load-module', 'module-alsa-sink',
      `device=hw:${dev.card},${dev.device}`,
      `sink_name=${sinkName}`,
      `sink_properties=device.description="${description}"`]);
    if (r.err || !/^\d+$/.test(r.stdout)) {
      return { ok: false, error: r.stderr || (r.err && r.err.message) || 'load-module gave no module id' };
    }
    loaded.push(r.stdout.trim());
    return { ok: true };
  };

  const a = await load(SPLIT_ANALOG_SINK, analogDev, 'Normal Speaker (3.5mm)');
  const h = a.ok ? await load(SPLIT_HDMI_SINK, hdmiDev, 'TV Speaker (HDMI)') : a;

  if (!a.ok || !h.ok) {
    // Roll everything back - never leave the ward with no audio device.
    for (const id of loaded) await pactl(['unload-module', id]);
    if (splitPrevProfile) {
      await pactl(['set-card-profile', splitPrevProfile.card, splitPrevProfile.profile]);
      splitPrevProfile = null;
    }
    const err = (!a.ok ? a.error : h.error);
    logger.error(`[audio] split failed, card profile restored: ${err}`);
    return { ok: false, error: `Could not open the two outputs separately: ${err}` };
  }

  splitModuleIds = loaded;
  logger.info(`[audio] card split into ${SPLIT_ANALOG_SINK} + ${SPLIT_HDMI_SINK}`);

  AUDIO_MODE = 'none';           // force a fresh detect over the new sinks
  await detectAudioSinks();
  return { ok: true };
}

// Make sure tv and speaker are two DIFFERENT sinks, splitting the card if
// that is what it takes.
async function ensureTwoSinks() {
  await sinksReady();
  if (AUDIO_MODE === 'alsa') {
    return { ok: false, error: 'This Pi has no PulseAudio, so it can only play on one output at a time.' };
  }
  if (!AUDIO_ROUTES.tv || !AUDIO_ROUTES.speaker) {
    return { ok: false, error: 'Only one output was found on this Pi.' };
  }
  if (AUDIO_ROUTES.tv.sink !== AUDIO_ROUTES.speaker.sink) return { ok: true };
  return await splitCardIntoTwoSinks();
}

async function unloadCombine() {
  if (combineModuleId === null) return;
  await pactl(['unload-module', String(combineModuleId)]);
  combineModuleId = null;
}

// =====================================================================
// THE ACTUAL SWITCH
//
// output = 'tv' | 'speaker' | 'both'
//
// For a single output this is:
//   1. switch the PORT   <- the step the original code was missing
//   2. switch the default sink
//   3. unmute + full volume (the 3.5mm jack ships muted on many images)
//   3b. turn off PulseAudio's per-application device memory
//   4. move AND unmute streams that are already playing (Chromium), and
//      keep sweeping, because Chromium rebuilds them a moment later
//
// For 'both' it is: make sure two real sinks exist, build the combine sink
// over them, then point everything at the combine sink instead.
// =====================================================================
async function applyAudioOutput(output) {
  await sinksReady();

  // ---------- BOTH ----------
  if (output === 'both') {
    const two = await ensureTwoSinks();
    if (!two.ok) return { ok: false, error: two.error };

    const tvSink = AUDIO_ROUTES.tv.sink;
    const spSink = AUDIO_ROUTES.speaker.sink;

    // Point each real sink at the right port and make it audible first -
    // a combine sink feeding a muted slave is silent on that side and
    // looks like a wiring fault.
    for (const r of [AUDIO_ROUTES.tv, AUDIO_ROUTES.speaker]) {
      if (r.port) await pactl(['set-sink-port', r.sink, r.port]);
      await pactl(['set-sink-mute', r.sink, '0']);
      await pactl(['set-sink-volume', r.sink, '100%']);
    }

    // Rebuild rather than reuse, so a slave that has since disappeared
    // (HDMI cable pulled out) cannot leave a half-dead combine sink.
    await unloadCombine();

    const load = await pactl(['load-module', 'module-combine-sink',
      `sink_name=${COMBINE_SINK}`,
      `slaves=${tvSink},${spSink}`,
      'channels=2',
      'sink_properties=device.description="TV + Speaker"']);

    if (load.err || !/^\d+$/.test(load.stdout)) {
      const why = load.stderr || (load.err && load.err.message) || 'no module id returned';
      logger.error(`[audio] combine sink failed: ${why}`);
      return { ok: false, error: `Could not play on both outputs: ${why}. (module-combine-sink is a PulseAudio feature - a PipeWire system does not have it.)` };
    }
    combineModuleId = load.stdout.trim();

    await pactl(['set-default-sink', COMBINE_SINK]);
    await pactl(['set-sink-mute', COMBINE_SINK, '0']);
    await pactl(['set-sink-volume', COMBINE_SINK, '100%']);

    await disableStreamRestoreDeviceMemory();

    // Only real application streams are moved. The combine sink's own two
    // feeds are skipped by listMovableSinkInputs(), because moving those
    // onto the combine sink is a feedback loop.
    await moveAllStreamsTo(COMBINE_SINK);
    logger.info(`[audio] combine sink up over ${tvSink} + ${spSink}`);

    return { ok: true, output, sink: COMBINE_SINK, slaves: [tvSink, spSink] };
  }

  // ---------- SINGLE OUTPUT ----------
  const target = AUDIO_ROUTES[output];
  if (!target) {
    return { ok: false, error: `No "${output}" output found on this device. Open /audio-output/debug to see what the Pi is offering.` };
  }

  if (AUDIO_MODE === 'alsa') {
    const r = await amixer(['-c', '0', 'cset', 'numid=3', String(target.alsa)]);
    if (r.err) return { ok: false, error: r.stderr || r.err.message };
    return { ok: true, output, sink: `alsa:numid=3=${target.alsa}` };
  }

  // Leaving "both" - take the combine sink down first, otherwise streams
  // keep feeding it and carry on playing everywhere.
  await unloadCombine();

  // 1. Port first. On a one-sink/two-port Pi this single line is the fix.
  if (target.port) {
    const r = await pactl(['set-sink-port', target.sink, target.port]);
    if (r.err) logger.error(`[audio] set-sink-port failed: ${r.stderr || r.err.message}`);
  }

  // 2. New streams go to the chosen sink
  const setRes = await pactl(['set-default-sink', target.sink]);
  if (setRes.err && !target.port) {
    logger.error(`[audio] set-default-sink failed: ${setRes.stderr || setRes.err.message}`);
    return { ok: false, error: setRes.stderr || setRes.err.message };
  }

  // 3. Make sure the device can actually be heard
  await pactl(['set-sink-mute', target.sink, '0']);
  await pactl(['set-sink-volume', target.sink, '100%']);

  // 3b. Without this, Chromium is pinned to the sink it first played on and
  //     every new announcement goes straight back there whatever the
  //     default sink says. Cheap to re-check; it returns immediately once
  //     it has already been done.
  await disableStreamRestoreDeviceMemory();

  // 4. Chromium holds its streams open permanently AND rebuilds them a
  //    moment after it hears about the switch, so one pass is not enough.
  await moveAllStreamsTo(target.sink);

  return { ok: true, output, sink: target.sink, port: target.port || null };
}

// --- which output is live right now ----------------------------------
// Debian Bullseye ships PulseAudio 14.2, which has no `pactl
// get-default-sink` (that arrived in PA 15). Read it out of `pactl info`.
// In 'ports' mode both outputs share one sink, so the ACTIVE PORT is what
// decides the answer.
async function getCurrentAudioOutput() {
  await sinksReady();

  if (AUDIO_MODE === 'alsa') {
    const r = await amixer(['-c', '0', 'cget', 'numid=3']);
    if (r.err) return { ok: false, error: r.stderr || r.err.message };
    const m = /:\s*values=(\d+)/.exec(r.stdout);
    const v = m ? Number(m[1]) : 0;
    return { ok: true, output: v === 2 ? 'tv' : (v === 1 ? 'speaker' : null),
             sink: `alsa:numid=3=${v}` };
  }

  const info = await pactl(['info']);
  if (info.err) return { ok: false, error: info.stderr || info.err.message };
  const m = /^Default Sink:\s*(.+)$/m.exec(info.stdout);
  const sink = m ? m[1].trim() : null;

  // The combine sink being the default is what "both" looks like.
  if (sink === COMBINE_SINK) return { ok: true, output: 'both', sink };

  if (AUDIO_MODE === 'ports') {
    const listed = await pactl(['list', 'sinks']);
    const sinks = listed.err ? [] : parseSinkList(listed.stdout);
    const s = sinks.find(x => x.name === AUDIO_ROUTES.tv.sink) || sinks[0];
    const active = s ? s.activePort : null;
    let output = null;
    if (active && AUDIO_ROUTES.tv && active === AUDIO_ROUTES.tv.port) output = 'tv';
    else if (active && AUDIO_ROUTES.speaker && active === AUDIO_ROUTES.speaker.port) output = 'speaker';
    return { ok: true, output, sink, port: active };
  }

  let output = null;
  if (sink && AUDIO_ROUTES.tv && AUDIO_ROUTES.tv.sink === sink) output = 'tv';
  else if (sink && AUDIO_ROUTES.speaker && AUDIO_ROUTES.speaker.sink === sink) output = 'speaker';
  return { ok: true, output, sink };
}

// Can this Pi play on both at once? True when there are already two
// separate sinks, or when there are two ALSA devices we could split into
// two sinks. Used to grey out the "Both" button rather than let it fail.
async function bothIsPossible() {
  await sinksReady();
  if (AUDIO_MODE === 'alsa' || AUDIO_MODE === 'none') return false;
  if (!AUDIO_ROUTES.tv || !AUDIO_ROUTES.speaker) return false;
  if (AUDIO_ROUTES.tv.sink !== AUDIO_ROUTES.speaker.sink) return true;
  const listing = await runAsPaUser('aplay', ['-l'], 5000);
  if (listing.err || !listing.stdout) return false;
  const devices = parseAplayDevices(listing.stdout);
  return devices.some(d => d.hdmi) && devices.some(d => !d.hdmi);
}

const VALID_OUTPUTS = ['tv', 'speaker', 'both'];

// Which output is active right now
app.get('/audio-output', async (req, res) => {
  const r = await getCurrentAudioOutput();
  if (!r.ok) {
    logger.error(`[audio] failed to read current output: ${r.error}`);
    return res.status(500).json({ ok: false, error: r.error });
  }
  res.json({
    ok: true,
    output: r.output,
    sink: r.sink,
    port: r.port || null,
    mode: AUDIO_MODE,
    sinks: AUDIO_ROUTES,
    // What the settings page should offer. An output with nothing behind
    // it is shown disabled instead of failing when it is pressed.
    available: {
      tv:      !!AUDIO_ROUTES.tv,
      speaker: !!AUDIO_ROUTES.speaker,
      both:    await bothIsPossible()
    }
  });
});

// Switch output.  Body: { "output": "tv" | "speaker" | "both" }
app.put('/audio-output', async (req, res) => {
  const output = String((req.body && req.body.output) || '').toLowerCase();
  if (!VALID_OUTPUTS.includes(output)) {
    return res.status(400).json({ ok: false, error: 'output must be "tv", "speaker" or "both"' });
  }

  const r = await applyAudioOutput(output);
  if (!r.ok) return res.status(500).json({ ok: false, error: r.error });

  // Remember the choice so it survives a reboot
  try {
    await redisClient.set('audioOutput', output);
  } catch (e) {
    logger.error(`[audio] could not persist audioOutput: ${e.message}`);
  }

  logger.info(`{"type":"audioOutput","output":"${output}","sink":"${r.sink}","mode":"${AUDIO_MODE}"}`);
  io.emit('audioOutputChanged', { output, sink: r.sink });

  // The display pages rebuild their announcement audio when they receive
  // the event above, and those brand-new streams would otherwise stay on
  // the old output. Sweep once more after the browsers have caught up.
  setTimeout(() => {
    moveAllStreamsTo(r.sink, 3, 500)
      .catch(e => logger.error(`[audio] late sweep failed: ${e.message}`));
  }, 1200);

  res.json({ ok: true, output, sink: r.sink, port: r.port, slaves: r.slaves, mode: AUDIO_MODE });
});

// Re-run device detection. Plugging an HDMI cable in can make a whole
// sound device appear, and without this the page keeps showing boot state.
app.put('/audio-output/detect', async (req, res) => {
  AUDIO_MODE = 'none';
  await detectAudioSinks();
  const cur = await getCurrentAudioOutput();
  res.json({ ok: true, mode: AUDIO_MODE, routes: AUDIO_ROUTES, current: cur.output });
});

// Play a test sound.
//
// CAREFUL when using this to judge whether switching works: this plays
// through paplay, which is a DIFFERENT application from Chromium, so it can
// happily come out of the speaker while the real call announcements are
// still going to the TV. Always confirm with a real calling unit press.
//
// In 'ports' mode both outputs share one sink, so testing the other output
// has to switch to it - that is what `switched` in the reply means.
app.put('/audio-output/test', async (req, res) => {
  const output = String((req.body && req.body.output) || '').toLowerCase();
  if (!VALID_OUTPUTS.includes(output)) {
    return res.status(400).json({ ok: false, error: 'output must be "tv", "speaker" or "both"' });
  }

  await sinksReady();
  const wav = '/usr/share/sounds/alsa/Front_Center.wav';
  let switched = false;
  let device;

  if (output === 'both') {
    const cur = await getCurrentAudioOutput();
    if (cur.output !== 'both') {
      const r = await applyAudioOutput('both');
      if (!r.ok) return res.status(500).json({ ok: false, error: r.error });
      switched = true;
    }
    device = COMBINE_SINK;
  } else {
    const target = AUDIO_ROUTES[output];
    if (!target) return res.status(404).json({ ok: false, error: `no ${output} output found` });

    if (AUDIO_MODE === 'ports' || AUDIO_MODE === 'alsa') {
      const r = await applyAudioOutput(output);
      if (!r.ok) return res.status(500).json({ ok: false, error: r.error });
      switched = true;
    } else {
      await pactl(['set-sink-mute', target.sink, '0']);
      await pactl(['set-sink-volume', target.sink, '100%']);
      if (target.port) await pactl(['set-sink-port', target.sink, target.port]);
    }
    device = target.sink;
  }

  const r = (AUDIO_MODE === 'alsa')
    ? await runAsPaUser('aplay', [wav], 10000)
    : await runAsPaUser('paplay', [`--device=${device}`, wav], 10000);

  if (r.err) {
    logger.error(`[audio] test playback failed: ${r.stderr || r.err.message}`);
    return res.status(500).json({ ok: false, error: r.stderr || r.err.message, switched });
  }
  res.json({ ok: true, switched });
});

// Diagnostics. Open http://<pi-ip>:8001/audio-output/debug in a browser
// (it asks for the admin login) to see exactly what the Pi is offering -
// no ssh needed.
app.get('/audio-output/debug', async (req, res) => {
  const [info, sinks, shortSinks, inputs, cards, modules, aplayL, ctrls, route] = await Promise.all([
    pactl(['info']),
    pactl(['list', 'sinks']),
    pactl(['list', 'short', 'sinks']),
    pactl(['list', 'short', 'sink-inputs']),
    pactl(['list', 'short', 'cards']),
    pactl(['list', 'short', 'modules']),
    runAsPaUser('aplay', ['-l'], 5000),
    amixer(['-c', '0', 'controls']),
    amixer(['-c', '0', 'cget', 'numid=3'])
  ]);

  const dump = (label, r) =>
    `===== ${label} =====\n${r.err ? '(failed) ' + (r.stderr || r.err.message) : (r.stdout || '(empty)')}\n`;

  res.type('text/plain').send([
    `runningAsUid: ${typeof process.getuid === 'function' ? process.getuid() : 'n/a'}`,
    `paUser: ${PA_USER} (uid ${PA_UID})`,
    `detectionMode: ${AUDIO_MODE}`,
    `routes: ${JSON.stringify(AUDIO_ROUTES, null, 2)}`,
    `combineModuleId: ${combineModuleId}`,
    `splitModuleIds: ${JSON.stringify(splitModuleIds)}`,
    `splitPrevProfile: ${JSON.stringify(splitPrevProfile)}`,
    '',
    dump('pactl info', info),
    dump('pactl list short sinks', shortSinks),
    dump('pactl list sinks', sinks),
    dump('pactl list short sink-inputs', inputs),
    dump('pactl list short cards', cards),
    dump('pactl list short modules', modules),
    dump('aplay -l', aplayL),
    dump('amixer -c 0 controls', ctrls),
    dump('amixer -c 0 cget numid=3', route)
  ].join('\n'));
});

// Detect sinks and re-apply the saved choice. Called once at startup,
// AFTER loadData() so redisClient is already connected.
//
// PulseAudio restarts with the desktop session, so any split or combine
// sink from the last run is gone by now - "both" is rebuilt from scratch
// rather than assumed to still be there. The stream-restore setting is
// gone with it too, which is why it is re-applied here on every boot.
async function restoreAudioOutput() {
  try {
    combineModuleId = null;
    splitModuleIds = [];
    splitPrevProfile = null;

    await disableStreamRestoreDeviceMemory();

    AUDIO_MODE = 'none';            // force a fresh detect
    await detectAudioSinks();

    const saved = await redisClient.get('audioOutput');
    if (!saved || !VALID_OUTPUTS.includes(saved)) {
      logger.info('[audio] no saved audio output, leaving system default');
      return;
    }
    const r = await applyAudioOutput(saved);
    if (r.ok) logger.info(`[audio] restored saved output: ${AUDIO_LABELS[saved]}`);
    else      logger.error(`[audio] could not restore saved output: ${r.error}`);
  } catch (e) {
    logger.error(`[audio] restoreAudioOutput error: ${e.message}`);
  }
}

// =====================================================================
// DAILY MIDNIGHT CLEANUP - keeps a rolling LOG_PERIOD_DAYS window
// =====================================================================

const DAILY_CLEANUP = {
  enabled: true,        // false = turn the whole thing off
  resetCounters: true,  // nightly reset of average response time + total calls
  reboot: false         // true = also reboot the Pi at midnight (see note)
};
// LOG_PERIOD_DAYS (near the top of this file) controls the rolling window
// size. Every day, files older than that window are deleted one day at a
// time by deleteOldLogs() below - there is no all-at-once wipe. The only
// all-at-once wipe is the manual "Reset All Report Data" button on the
// settings page (deleteAllLogs() / DELETE /logs/all).

// NOTE on reboot: leaving this false is safer. The cleanup works fine without
// one, and a reboot takes the nurse call system offline for 1-2 minutes. If
// you set it to true, the reboot is SKIPPED whenever a call is still active on
// screen, so a waiting patient is never dropped.

async function runDailyCleanup() {
  logger.info('{"type":"dailyCleanup","stage":"start"}');

  // 1. Rolling log cleanup: delete anything older than the LOG_PERIOD_DAYS
  //    window, one day at a time. Keeps sliding forward - never resets to
  //    zero.
  try {
    const deletedFiles = await deleteOldLogs(LOG_PERIOD_DAYS);
    if (deletedFiles.length) {
      logger.info(`[cleanup] rolling window: removed ${deletedFiles.length} day(s) older than ${LOG_PERIOD_DAYS} days`);
    } else {
      logger.info(`[cleanup] rolling window: nothing older than ${LOG_PERIOD_DAYS} days`);
    }
  } catch (e) {
    logger.error(`[cleanup] rolling cleanup failed: ${e.message}`);
  }

  // 2. Reset the counters shown on the display
  if (DAILY_CLEANUP.resetCounters) {
    try {
      await redisClient.set('TAT', '0');
      await redisClient.set('callCount', '0');
      await redisClient.set('callCountResetMonth', dayjs().format('YYYY-MM'));

      // Clear leftover call-start markers for beds that were never reset.
      // Without this they build up in Redis forever. Beds with a call still
      // active are left alone so their response time is still measured.
      const stale  = await redisClient.keys('callStart:*');
      const active = new Set(settings.filter(b => b.status !== 0)
                                     .map(b => `callStart:${b.device}`));
      const toDrop = stale.filter(k => !active.has(k));
      if (toDrop.length) await redisClient.del(toDrop);

      const { TAT, callCount } = await getTATAndCallCount();
      io.emit('countersReset', { TAT, callCount });
      logger.info(`[cleanup] counters reset, ${toDrop.length} stale key(s) cleared`);
    } catch (e) {
      logger.error(`[cleanup] counter reset failed: ${e.message}`);
    }
  }

  // 3. Optional reboot - only when nobody is waiting
  if (DAILY_CLEANUP.reboot) {
    const activeCalls = settings.filter(b => b.status !== 0);
    if (activeCalls.length > 0) {
      logger.warn(`[cleanup] reboot skipped - ${activeCalls.length} call(s) still active`);
    } else {
      logger.info('[cleanup] rebooting now');
      exec('sudo reboot', (err) => {
        if (err) logger.error(`[cleanup] reboot failed: ${err.message}`);
      });
    }
  }

  logger.info('{"type":"dailyCleanup","stage":"done"}');
}

// The date is checked once a minute instead of using a countdown timer. This
// matters here: the /options page can change the Pi's system clock with
// `date -s`, and a countdown would be thrown off by that. A once-a-minute date
// check always fires correctly, even after a clock change or a power cut.
let lastCleanupDay = dayjs().format('YYYY-MM-DD');

function startDailyCleanupWatcher() {
  if (!DAILY_CLEANUP.enabled) {
    logger.info('[cleanup] daily cleanup is disabled');
    return;
  }
  setInterval(async () => {
    const today = dayjs().format('YYYY-MM-DD');
    if (today !== lastCleanupDay) {
      lastCleanupDay = today;
      await runDailyCleanup();
    }
  }, 60 * 1000);
  logger.info(`[cleanup] watcher started (periodDays=${LOG_PERIOD_DAYS}, reboot=${DAILY_CLEANUP.reboot})`);
}

// Also tidy up on startup, in case the Pi was switched off for a while.
async function cleanupOnStartup() {
  if (!DAILY_CLEANUP.enabled) return;
  try {
    const deletedFiles = await deleteOldLogs(LOG_PERIOD_DAYS);
    if (deletedFiles.length) {
      logger.info(`[cleanup] startup: removed ${deletedFiles.length} day(s) older than ${LOG_PERIOD_DAYS} days`);
    } else {
      logger.info(`[cleanup] startup: rolling window already within ${LOG_PERIOD_DAYS} days`);
    }
  } catch (e) {
    logger.error(`[cleanup] startup cleanup failed: ${e.message}`);
  }
}

// Run the cleanup by hand, for testing. Needs the admin login:
//   curl -u admin:YOURPASS -X PUT http://localhost:8001/cleanup/run
app.put('/cleanup/run', async (req, res) => {
  if (req.userRole !== 'admin') {
    return res.status(403).json({ error: 'Admin only' });
  }
  await runDailyCleanup();
  res.json({ success: true, message: 'Cleanup run manually' });
});

const PORT = 8001;
server.listen(PORT, '0.0.0.0', async () => {
  // Log housekeeping runs FIRST and needs no database. If Redis is down,
  // loadData() below throws and everything after it is skipped - so with the
  // cleanup at the end, a Redis outage meant logs grew forever with nothing
  // to stop them. Neither of these two calls touches Redis.
  await cleanupOnStartup();
  startDailyCleanupWatcher();

  try {
    await loadData();
    resetAll();
    await saveData();
  } catch (e) {
    // Same reasoning as the fatal handlers at the bottom of this file:
    // a nurse call system that is up and degraded beats one that is down.
    logger.error(`[startup] could not load or save data: ${e.message}`);
  }

  logger.info(`restart`);
  await restoreAudioOutput();
});

// Set to true only while chasing a connection problem. Every browser
// reconnect writes a line, and an unstable display can produce tens of
// thousands a day - this was the main reason the logs grew ~25 MB/day and
// eventually filled the card. Keeping 3 months of history is only affordable
// with this off. Real call events are unaffected either way.
const LOG_SOCKET_RELOADS = false;

let reloadCount = 0;

io.on('connection', (socket) => {
  reloadCount++;
  if (LOG_SOCKET_RELOADS) logger.info('reload');

  socket.on('message', (msg) => {
    io.emit('message', msg);
  });

  socket.on('disconnect', () => {
  });
});

// Instead of one line per reconnect, write a single summary line each hour.
// That keeps the diagnostic value (you can still see a display flapping)
// for a few hundred bytes a day rather than tens of megabytes.
setInterval(() => {
  if (reloadCount > 0) {
    logger.info(`{"type":"connections","count":${reloadCount},"periodMins":60}`);
    reloadCount = 0;
  }
}, 60 * 60 * 1000);

// =====================================================================
// LAST-RESORT SAFETY NET
//
// This is a nurse call system: staying up while degraded is far better than
// exiting cleanly. Node's default is to terminate the process on an
// unhandled promise rejection, and under Express 4 any async route handler
// that throws produces exactly that - so a single bad request could take
// every display and calling unit offline at once. These two handlers log the
// fault and keep the system running instead.
//
// They are a backstop, not an excuse: anything appearing here is a real bug
// and should be fixed. Check the logs for "[fatal]" periodically.
// =====================================================================
process.on('unhandledRejection', (reason) => {
  const msg = (reason && reason.stack) ? reason.stack : String(reason);
  logger.error(`[fatal] unhandled rejection - system kept running: ${msg}`);
  console.error('[fatal] unhandled rejection:', reason);
});

process.on('uncaughtException', (err) => {
  logger.error(`[fatal] uncaught exception - system kept running: ${err && err.stack ? err.stack : err}`);
  console.error('[fatal] uncaught exception:', err);
});

process.on('SIGINT', async () => {
  logger.info('shutdown');
  try { await redisClient.quit(); } catch (e) { /* already closed */ }
  process.exit(0);
});

console.log(`Server is running on port ${PORT}`);