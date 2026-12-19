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
import { client, xml } from '@xmpp/client';
import mqtt from 'mqtt'
import stream from 'stream';
import dotenv from 'dotenv';
dotenv.config();

const mClient = mqtt.connect("mqtt://localhost");

let meshState = { gateway: "unknown", updated: 0, nodes: {} };
let meshEvents = [];
const MESH_EVENT_LIMIT = 100;

mClient.on('connect', () => {
  mClient.subscribe(['mesh/nodes', 'mesh/event']);
  console.log('[mqtt] connected, subscribed to mesh/nodes + mesh/event');
});

mClient.on('message', (topic, payload) => {
  try {
    const data = JSON.parse(payload.toString());
    if (topic === 'mesh/nodes') {
      meshState = data;
      io.emit('meshState', meshState);
    } else if (topic === 'mesh/event') {
      meshEvents.push(data);
      if (meshEvents.length > MESH_EVENT_LIMIT) meshEvents.shift();
      io.emit('meshEvent', data);
    }
  } catch (e) {
    console.error(`[mqtt] bad payload on ${topic}: ${e.message}`);
  }
});

process.env.NODE_TLS_REJECT_UNAUTHORIZED = "0";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const LOG_DIR = path.join(__dirname, 'logs');
fs.mkdirSync(LOG_DIR, { recursive: true });

const app = express();
const server = http.createServer(app);
const io = new Server(server);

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

const upload = multer({ storage });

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

const logStream = new DailyRotatingStream(LOG_DIR);

const streams = [
  { stream: process.stdout },
  { stream: logStream }
];

const logger = pino({
  level: 'info',
  timestamp: pino.stdTimeFunctions.isoTime
}, pinoMultiStream.multistream(streams));

const LOG_PERIOD_DAYS = 90;

function reportOldestAllowed() {
  return dayjs().subtract(LOG_PERIOD_DAYS - 1, 'day').startOf('day');
}

const MAX_REPORT_BYTES = 60 * 1024 * 1024;

function clampReportRange(startDate, endDate) {
  const oldestAllowed = reportOldestAllowed();
  const newestAllowed = dayjs().endOf('day');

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
  if (end.isBefore(start)) {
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

async function deleteOldLogs(keepDays) {
  const cutoffDate = dayjs().startOf('day').subtract(Math.max(0, keepDays - 1), 'day');
  const files = await fastGlob(`${LOG_DIR}/*.log`);
  const deletedFiles = [];

  for (const file of files) {
    const fileDate = dayjs(path.basename(file, '.log'));
    if (!fileDate.isValid()) continue;
    if (fileDate.isBefore(cutoffDate)) {
      try {
        await fsl.unlink(file);
        deletedFiles.push(file);
      } catch (err) {
        logger.error(`[cleanup] could not delete ${file}: ${err.message}`);
      }
    }
  }

  return deletedFiles;
}

async function deleteAllLogs() {
  const files = await fastGlob(`${LOG_DIR}/*.log`);
  const deleted = [];
  const failed = [];

  for (const file of files) {
    try {
      await fsl.unlink(file);
      deleted.push(path.basename(file));
    } catch (err) {
      if (err.code === 'ENOENT') continue;
      failed.push(path.basename(file));
      logger.error(`[logs] could not delete ${file}: ${err.message}`);
    }
  }

  logStream.reset();

  return { deleted, failed };
}

// ==============================
// Dual-User Basic Auth System
// ==============================
import url from 'url';

const USERS = {
  admin: process.env.ADMIN_PASS,
  user: process.env.USER_PASS
};

// Whitelist of public routes (glob-style), method-agnostic - matches any
// HTTP method (GET/POST/PUT/DELETE) for the path.
const publicPatterns = [
  '/', '/index.html',
  '/report.html', '/report/window',
  '/css/*', '/js/*', '/img/*', '/voice/*',
  '/public/*', '/assets/*',
  '/socket.io/*', '/options', '/calling_units',
  '/beds*', '/bed/*', '/room/*',
  '/call*', '/reset*', '/extra*', '/emergency*',
  '/mesh*',
  '/nursehead*',
  '/reminders/active',
  '/reminder/reset/*',
  '/reboot', '*.jpg', '*.png'
];

// GET-only public routes: the path also has a DESTRUCTIVE method (DELETE
// /logs, DELETE /logs/all) that must stay behind the login, so it can't go
// in publicPatterns above (which matches every method). Only a GET request
// to these paths skips the login; DELETE (or anything else) still needs
// Basic Auth credentials.
const publicGetOnlyPatterns = [
  '/logs'
];

function globToRegex(pattern) {
  if (pattern === '/') return /^\/$/;
  const escaped = pattern.replace(/[-/\\^$+?.()|[\]{}]/g, '\\$&');
  const regexStr = '^' + escaped.replace(/\*/g, '.*') + '$';
  return new RegExp(regexStr);
}

const publicRegexes = publicPatterns.map(globToRegex);
const publicGetOnlyRegexes = publicGetOnlyPatterns.map(globToRegex);

function isPublicPath(pathname, method) {
  if (publicRegexes.some(re => re.test(pathname))) return true;
  if (method === 'GET' && publicGetOnlyRegexes.some(re => re.test(pathname))) return true;
  return false;
}

function selectiveAuth(req, res, next) {
  const pathname = req.path || url.parse(req.originalUrl || req.url).pathname || '/';
  if (isPublicPath(pathname, req.method)) return next(); // skip public routes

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

  req.userRole = user === 'admin' ? 'admin' : 'user';
  return next();
}

app.use(selectiveAuth);

app.set("view engine", "ejs");
app.set("views", "./views");

app.use(express.static('static'));

app.get('/settings', (req, res) => {
  res.sendFile(path.join(__dirname, 'static', 'settings.html'));
});

app.get('/nursehead', (req, res) => {
  res.sendFile(path.join(__dirname, 'static', 'nursehead.html'));
});

app.get('/reminders-page', (req, res) => {
  res.sendFile(path.join(__dirname, 'static', 'reminders.html'));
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
  "escalationTime":2,
  "notResetTime":5,
  "escalationEmergencyNow":true
};

const redisClient = createClient({
  url: 'redis://localhost:6379'
});

redisClient.on('error', (err) => {
  logger.error('redis', err);
});

async function ensureRedisVars() {
  await redisClient.set('TAT', '0', { NX: true });
  await redisClient.set('callCount', '0', { NX: true });
  const currentMonth = dayjs().format('YYYY-MM');
  await redisClient.set('callCountResetMonth', currentMonth, { NX: true });
}

async function incrementCallCount() {
  const currentMonth = dayjs().format('YYYY-MM');
  const storedMonth = await redisClient.get('callCountResetMonth');
  if (storedMonth !== currentMonth) {
    await redisClient.set('callCount', '0');
    await redisClient.set('callCountResetMonth', currentMonth);
  }
  await redisClient.incr('callCount');
}

async function setCallStart(device) {
  const ts = Math.floor(Date.now() / 1000);
  await redisClient.set(`callStart:${device}`, String(ts));
}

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
    return { updated: false };
  }
  const callStart = Number(callStartStr);
  const nowSec = Math.floor(Date.now() / 1000);
  const Tc = Math.max(0, nowSec - callStart);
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

let reminders = [];
let activeReminders = {};
const REMINDER_REPEAT_SEC = 30;

let reminderFireMarks = {};

async function saveReminders() {
  try {
    await redisClient.set('reminders', JSON.stringify(reminders));
    if (typeof redisClient.save === 'function') await redisClient.save();
  } catch (e) {
    logger.error(`[reminder] could not save: ${e.message}`);
  }
}

function newReminderId() {
  return 'rem' + Date.now().toString(36) + Math.floor(Math.random() * 1000);
}

function normalizeReminder(body, existing) {
  const r = existing ? { ...existing } : { id: newReminderId() };
  r.text    = String(body.text    !== undefined ? body.text    : (r.text    || '')).trim();
  r.device  = String(body.device  !== undefined ? body.device  : (r.device  || '')).trim();
  r.bed     = String(body.bed     !== undefined ? body.bed     : (r.bed     || '')).trim();
  r.room    = String(body.room    !== undefined ? body.room    : (r.room    || '')).trim();
  r.time    = String(body.time    !== undefined ? body.time    : (r.time    || '')).trim();
  r.voice   = String(body.voice   !== undefined ? body.voice   : (r.voice   || '')).trim();
  r.image   = String(body.image   !== undefined ? body.image   : (r.image   || '')).trim();
  r.color   = String(body.color   !== undefined ? body.color   : (r.color   || '#7c3aed')).trim();
  const en  = body.enabled !== undefined ? body.enabled : (existing ? existing.enabled : true);
  r.enabled = (en === true || en === 'true' || en === 1 || en === '1');
  return r;
}

function validateReminder(r) {
  if (!r.text)   return 'Reminder text is required';
  if (!r.device) return 'Please choose a bed';
  if (!/^\d{1,2}:\d{2}$/.test(r.time)) return 'Time must be in HH:MM (24-hour) form';
  return null;
}

function decorateReminder(r) {
  const bedCfg = settings.find(b => String(b.device) === String(r.device));
  return {
    ...r,
    bed:  (bedCfg && bedCfg.room)    ? bedCfg.room    : r.bed,
    room: (bedCfg && bedCfg.section) ? bedCfg.section : r.room
  };
}

function fireReminder(r, opts = {}) {
  const full = decorateReminder(r);
  const nowSec = Math.floor(Date.now() / 1000);

  activeReminders[full.device] = {
    ...full,
    firedAt: nowSec,
    lastAnnounceAt: 0,
    manual: !!opts.manual
  };

  logger.info(JSON.stringify({
    type: 'reminder', device: full.device, bed: full.bed,
    room: full.room, text: full.text, id: full.id,
    manual: !!opts.manual
  }));

  io.emit('reminderUpdate', activeReminders[full.device]);
  return activeReminders[full.device];
}

function clearReminderForDevice(device) {
  const a = activeReminders[device];
  if (!a) return false;
  delete activeReminders[device];

  logger.info(JSON.stringify({
    type: 'reminderReset', device: device, bed: a.bed, id: a.id,
    waitedSec: Math.floor(Date.now() / 1000) - (a.firedAt || 0)
  }));

  io.emit('reminderUpdate', { device: device, id: a.id, status: 0, cleared: true });
  return true;
}

function reminderRepeatTick() {
  const nowSec = Math.floor(Date.now() / 1000);
  Object.keys(activeReminders).forEach(device => {
    const a = activeReminders[device];
    if (nowSec - (a.lastAnnounceAt || 0) >= REMINDER_REPEAT_SEC) {
      a.lastAnnounceAt = nowSec;
      io.emit('reminderAnnounce', a);
    }
  });
}

function checkReminderSchedule() {
  const now = dayjs();
  const hhmm  = now.format('HH:mm');
  const stamp = now.format('YYYY-MM-DD HH:mm');

  reminders.forEach(r => {
    if (!r.enabled || !r.device || !r.time) return;
    const t = r.time.length === 4 ? '0' + r.time : r.time;
    if (t !== hhmm) return;
    if (reminderFireMarks[r.id] === stamp) return;
    reminderFireMarks[r.id] = stamp;
    fireReminder(r);
  });

  const today = now.format('YYYY-MM-DD');
  Object.keys(reminderFireMarks).forEach(id => {
    if (!String(reminderFireMarks[id]).startsWith(today)) delete reminderFireMarks[id];
  });
}

function startReminderEngine() {
  setInterval(checkReminderSchedule, 10 * 1000);
  setInterval(reminderRepeatTick, 2 * 1000);
  logger.info(`[reminder] engine started (repeat every ${REMINDER_REPEAT_SEC}s)`);
}

async function loadData() {
  await redisClient.connect();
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

  if (options.escalationTime === undefined) options.escalationTime = 2;
  if (options.notResetTime === undefined) options.notResetTime = 5;
  if (options.escalationEmergencyNow === undefined) options.escalationEmergencyNow = true;

  try {
    const jsonReminders = await redisClient.get('reminders');
    reminders = jsonReminders ? JSON.parse(jsonReminders) : [];
    if (!Array.isArray(reminders)) reminders = [];
    logger.info(`[reminder] loaded ${reminders.length} reminder(s)`);
  } catch (e) {
    reminders = [];
    logger.error(`[reminder] could not load: ${e.message}`);
  }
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

const LORA_CALL_SIGNALS = ["nurse", "emergency", "toilet", "house", "pantry"];
const WIFI_SIGNAL_MAP = { nurse: "nurse", toilet: "nurse", house: "nurse",
                          pantry: "nurse", emergency: "emer", reset: "reset" };

function publishToDevice(device, signal, opts = {}){
  let dev = "dev"+parseInt(device)
  console.log("[debug]\t", dev, signal, opts.fromMesh ? "(mesh origin - LoRa echo suppressed)" : "");
  mClient.publish(dev, WIFI_SIGNAL_MAP[signal] || signal);
  if (opts.fromMesh) return;
  if (signal === "reset") {
    mClient.publish("reset/" + dev, "reset");
  } else if (LORA_CALL_SIGNALS.includes(signal)) {
    mClient.publish("call/" + dev, signal);
  }
}
function reset(device, opts) {
  const found = settings.find(item => item.device === device);
  if (found && found.status != 0) {
    found.status = 0;
    publishToDevice(device,"reset", opts);
    return true;
  }
  return false;
}

function call(device, opts) {
  const found = settings.find(item => item.device === device);
  if (found && found.status === 0) {
    found.status = 1;
    publishToDevice(device,"nurse", opts);
    return true;
  }
  return false;
}

function toilet(device, signal, opts, statusCode) {
  const found = settings.find(item => item.device === device);
  if (found && found.status === 0) {
    found.status = statusCode || 2;
    publishToDevice(device, signal || "nurse", opts);
    return true;
  }
  return false;
}

function extra1(device, opts) {
  const found = settings.find(item => item.device === device);
  if (!found) {
    logger.warn(`[extra1] unknown device "${device}" - ignoring`);
    return false;
  }
  if (found && found.status === 0) {
    publishToDevice(device,"toilet", opts);
    found.status = 2;
    return true;
  }
  return false;
}

function emer(device, opts) {
  const found = settings.find(item => item.device === device);
  console.log("")
  if (found && found.status > 0 && found.status !== 5) {
    found.status = 5;
    publishToDevice(device,"emergency", opts);
    return true;
  }
  return false;
}

function isFromMesh(req) {
  return !!(req.body && req.body.rssi !== undefined);
}

app.use(bodyParser.json());
app.use(bodyParser.urlencoded({ extended: true }));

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
    if ('delayTime' in updates) {
      options.delayTime = updates.delayTime;
      await redisClient.set('options', JSON.stringify(options));
      io.emit('optionsUpdate', options);
    }

    if ('dateTime' in updates) {
      const dateObj = new Date(updates.dateTime);
      if (!isNaN(dateObj)) {
        const formatted = `${dateObj.getFullYear()}-${String(dateObj.getMonth() + 1).padStart(2, '0')}-${String(dateObj.getDate()).padStart(2, '0')} ${String(dateObj.getHours()).padStart(2, '0')}:${String(dateObj.getMinutes()).padStart(2, '0')}:${String(dateObj.getSeconds()).padStart(2, '0')}`;
        exec(`sudo date -s "${formatted}"`);
        exec(`sudo hwclock -w`);
      }
    }

    if (updates.resetTAT) await redisClient.set('TAT', '0');
    if (updates.resetTotalCalls) await redisClient.set('callCount', '0');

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

app.put('/options', async (req, res) => {
  const { clientTimestamp, ...updatedOptions } = req.body;

  if (clientTimestamp) {
      updatedOptions.clientTimestamp = clientTimestamp;
      logger.info(`Options updated with client timestamp: ${clientTimestamp}`);

      try {
          const dateObj = new Date(clientTimestamp);

          if (isNaN(dateObj.getTime())) {
              throw new Error('Invalid client timestamp format');
          }

          const year = dateObj.getFullYear();
          const month = String(dateObj.getMonth() + 1).padStart(2, '0');
          const day = String(dateObj.getDate()).padStart(2, '0');
          const hours = String(dateObj.getHours()).padStart(2, '0');
          const minutes = String(dateObj.getMinutes()).padStart(2, '0');
          const seconds = String(dateObj.getSeconds()).padStart(2, '0');

          const formattedDateTime = `${year}-${month}-${day} ${hours}:${minutes}:${seconds}`;
          console.log(`sudo date -s "${formattedDateTime}"`)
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

  options = updatedOptions;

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
  setTimeout(() => {
    exec('sudo reboot', (error) => {
      if (error) {
        console.error(`Reboot error: ${error}`);
      }
    });
  }, 1000);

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

      const countdown = setInterval(function() {
        seconds--;
        timerElement.text(seconds);

        const progressPercentage = 100 - (seconds / 60 * 100);
        progressBar.css('width', progressPercentage + '%');

        if (seconds <= 0) {
          clearInterval(countdown);
          window.location.href = 'http://192.168.0.200:8001/settings.html';
        }
      }, 1000);
    });
  </script>
</body>
</html>
  `);
});

app.get('/mesh', (req, res) => {
  res.sendFile(path.join(__dirname, 'static', 'mesh.html'));
});

app.get('/mesh/state', (req, res) => {
  res.json({ state: meshState, events: meshEvents, beds: settings });
});

app.put('/mesh/cmd', (req, res) => {
  const cmd = String((req.body && req.body.cmd) || '').toLowerCase();
  if (!['nodes', 'beacon', 'build'].includes(cmd)) {
    return res.status(400).json({ success: false, message: 'cmd must be nodes | beacon | build' });
  }
  mClient.publish('mesh/cmd', cmd);
  logger.info(`{"type":"meshCmd","cmd":"${cmd}"}`);
  res.json({ success: true, cmd });
});

app.get('/report/window', (req, res) => {
  const start = reportOldestAllowed();
  const today = dayjs().startOf('day');
  res.json({
    start: start.format('YYYY-MM-DD'),
    end: today.format('YYYY-MM-DD'),
    periodDays: LOG_PERIOD_DAYS
  });
});

app.get('/beds', async (req, res) => {
  const starts = await getActiveCallStarts();
  res.json(settings.map(b => (
    starts[b.device] !== undefined ? { ...b, callStart: starts[b.device] } : b
  )));
});

app.get('/reminders/active', (req, res) => {
  res.json(Object.values(activeReminders));
});

app.put('/reminder/reset/:device', (req, res) => {
  const cleared = clearReminderForDevice(String(req.params.device));
  res.json({ success: true, cleared });
});

app.get('/reminders', (req, res) => {
  res.json(reminders.map(decorateReminder));
});

app.post('/reminders', async (req, res) => {
  const r = normalizeReminder(req.body || {});
  const err = validateReminder(r);
  if (err) return res.status(400).json({ success: false, message: err });

  reminders.push(r);
  await saveReminders();
  io.emit('remindersUpdate', reminders.map(decorateReminder));
  logger.info(JSON.stringify({ type: 'reminderAdd', id: r.id, device: r.device, time: r.time }));
  res.json({ success: true, reminder: decorateReminder(r) });
});

app.put('/reminders/:id', async (req, res) => {
  const idx = reminders.findIndex(r => r.id === req.params.id);
  if (idx === -1) return res.status(404).json({ success: false, message: 'Reminder not found' });

  const updated = normalizeReminder(req.body || {}, reminders[idx]);
  const err = validateReminder(updated);
  if (err) return res.status(400).json({ success: false, message: err });

  reminders[idx] = updated;
  await saveReminders();
  io.emit('remindersUpdate', reminders.map(decorateReminder));
  logger.info(JSON.stringify({ type: 'reminderEdit', id: updated.id, device: updated.device, time: updated.time }));
  res.json({ success: true, reminder: decorateReminder(updated) });
});

app.delete('/reminders/:id', async (req, res) => {
  const idx = reminders.findIndex(r => r.id === req.params.id);
  if (idx === -1) return res.status(404).json({ success: false, message: 'Reminder not found' });

  const [removed] = reminders.splice(idx, 1);
  const active = activeReminders[removed.device];
  if (active && active.id === removed.id) clearReminderForDevice(removed.device);

  await saveReminders();
  io.emit('remindersUpdate', reminders.map(decorateReminder));
  logger.info(JSON.stringify({ type: 'reminderDelete', id: removed.id, device: removed.device }));
  res.json({ success: true });
});

app.put('/reminders/:id/test', (req, res) => {
  const r = reminders.find(x => x.id === req.params.id);
  if (!r) return res.status(404).json({ success: false, message: 'Reminder not found' });
  const fired = fireReminder(r, { manual: true });
  res.json({ success: true, reminder: fired });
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
  io.emit('mute', {});
  res.json({"success":true});
});

app.put('/call/:device', async (req, res) => {
  const device = req.params.device;
  const success = call(device, { fromMesh: isFromMesh(req) });
  const payload = req.body;

  if (success) {
    const deviceConfig = settings.find(item => item.device === device);
    deviceConfig["alternate"] = false;

    logger.info(`{"type":"call","device":"${device}","bed":"${deviceConfig["room"]}"}`);

    await incrementCallCount();
    await setCallStart(device);

    const { TAT, callCount } = await getTATAndCallCount();

    const emitPayload = {
      device: device,
      status: 1,
      bed: deviceConfig["room"],
      section: deviceConfig["section"],
      callStart: Math.floor(Date.now() / 1000),
      TAT,
      callCount
    };

    if (payload && typeof payload === 'object') {
      if (payload.battery !== undefined) {
        emitPayload.battery = payload.battery;
      }
      if (payload.rssi !== undefined) {
        emitPayload.rssi = payload.rssi;
      }
    }

    io.emit('deviceUpdate', emitPayload);

    const message = JSON.stringify({
      type: 'nurse_call',
      deviceId: device,
      deviceName: deviceConfig["room"],
      unitNo: options.unitNo,
      section: deviceConfig["section"],
      command: "screen"
    });

    await sendXMPPMessage('nurse@localhost', message);
    logger.debug(`Nurse call XMPP message sent for device ${device}`);

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra1/:device', async (req, res) => {
  const device = req.params.device;
  const success = extra1(device, { fromMesh: isFromMesh(req) });
  if (success) {
    if(settings.find(item => item.device === device)["toilet"]){
      settings.find(item => item.device === device)["alternate"] = true
    }
    else{
      settings.find(item => item.device === device)["alternate"] = false
    }
    logger.info(`{"type":"extra1","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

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

    const message = JSON.stringify({
      type: 'extra1_call',
      deviceId: device,
      deviceName: settings.find(item => item.device === device)["toilet"]?settings.find(item => item.device === device)["toilet"]:settings.find(item => item.device === device)["room"],
      unitNo: options.unitNo,
      section: settings.find(item => item.device === device)["section"],
      command:"screen"
    });
    await sendXMPPMessage('nurse@localhost', message);
    logger.debug(`Toilet call XMPP message sent for device ${device}`);

    res.json({ success: true, message: 'Call successful' });
  } else {
    console.log("extra1 call failure")
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra2/:device', async (req, res) => {
  const device = req.params.device;
  const success = toilet(device, "house", { fromMesh: isFromMesh(req) }, 3);
  if (success) {
    if(settings.find(item => item.device === device)["hKeeping"]){
      settings.find(item => item.device === device)["alternate"] = true
    }
    else{
      settings.find(item => item.device === device)["alternate"] = false
    }
    logger.info(`{"type":"extra2","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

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

    const message = JSON.stringify({
      type: 'extra2_call',
      deviceId: device,
      deviceName: settings.find(item => item.device === device)["room"],
      unitNo: options.unitNo,
      section: settings.find(item => item.device === device)["section"],
      command:"screen"
    });
    await sendXMPPMessage('nurse@localhost', message);
    logger.debug(`Toilet call XMPP message sent for device ${device}`);

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra3/:device', async (req, res) => {
  const device = req.params.device;
  const success = toilet(device, "pantry", { fromMesh: isFromMesh(req) }, 4);
  if (success) {
    if(settings.find(item => item.device === device)["pantry"]){
      settings.find(item => item.device === device)["alternate"] = true
    }
    else{
      settings.find(item => item.device === device)["alternate"] = false
    }
    logger.info(`{"type":"extra3","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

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

    const message = JSON.stringify({
      type: 'extra3_call',
      deviceId: device,
      deviceName: settings.find(item => item.device === device)["room"],
      unitNo: options.unitNo,
      section: settings.find(item => item.device === device)["section"],
      command:"screen"
    });
    await sendXMPPMessage('nurse@localhost', message);
    logger.debug(`Toilet call XMPP message sent for device ${device}`);

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/extra4/:device', async (req, res) => {
  const device = req.params.device;
  const success = toilet(device, "nurse", { fromMesh: isFromMesh(req) }, 6);
  console.log("this is the extra4 call");
  if (success) {
    settings.find(item => item.device === device)["alternate"] = false
    logger.info(`{"type":"extra4","device":"${device}","bed":"${settings.find(item => item.device === device)["room"]}"}`);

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

    const message = JSON.stringify({
      type: 'extra4_call',
      deviceId: device,
      deviceName: settings.find(item => item.device === device)["room"],
      unitNo: options.unitNo,
      section: settings.find(item => item.device === device)["section"],
      command:"screen"
    });
    await sendXMPPMessage('nurse@localhost', message);
    logger.debug(`Toilet call XMPP message sent for device ${device}`);

    res.json({ success: true, message: 'Call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Call failed' });
  }
});

app.put('/reset/:device', async (req, res) => {
  const device = req.params.device;

  const bed = settings.find(item => item.device === device);
  if (!bed) {
    logger.warn(`[reset] unknown device "${device}"`);
    return res.status(404).json({ success: false, message: 'Bed not found' });
  }
  const currentState = bed["status"];

  const hadCall = currentState !== 0;
  const clearedReminder = hadCall ? false : clearReminderForDevice(device);

  const success = reset(device, { fromMesh: isFromMesh(req) });

  if (success) {
    const tatResult = await computeAndUpdateTATOnReset(device);
    if (tatResult.updated) {
      logger.info(`TAT updated for device ${device}: Tc=${tatResult.Tc}s newTAT=${tatResult.newTAT}s`);
    } else {
      logger.info(`TAT not updated (no callStart) for device ${device}`);
    }

    var message;
    if(settings.find(item => item.device === device)["alternate"]){
      logger.info(`{"type":"reset","device":"${device}","bed":"${settings.find(item => item.device === device)["toilet"]?settings.find(item => item.device === device)["toilet"]:settings.find(item => item.device === device)["room"]}"}`);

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
      message = JSON.stringify({
        type: 'reset_call',
        deviceId: device,
        deviceName: settings.find(item => item.device === device)["room"],
        unitNo: options.unitNo,
        section: settings.find(item => item.device === device)["section"],
        command:"screen"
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
      message = JSON.stringify({
        type: 'reset_call',
        deviceId: device,
        deviceName: settings.find(item => item.device === device)["room"],
        unitNo: options.unitNo,
        section: settings.find(item => item.device === device)["section"],
        command:"screen"
      });
    }



    await sendXMPPMessage('nurse@localhost', message);
    logger.debug(`Reset call XMPP message sent for device ${device}`);

    res.json({
      success: true,
      message: 'Reset successful',
      reminderStillActive: !!activeReminders[device]
    });
  } else if (clearedReminder) {
    res.json({ success: true, message: 'Reminder reset' });
  } else {
    res.status(400).json({ success: false, message: 'Reset failed' });
  }
});

app.get('/advanced/:id', async (req, res) => {
  const id = req.params.id;

  let opts = options;
  try {
    const redisOpts = await redisClient.get('options');
    if (redisOpts) opts = JSON.parse(redisOpts);
  } catch (e) {
    console.error("Could not load options:", e);
  }

  const btn1 = opts.extraText1 || "Extra 1";
  const btn2 = opts.extraText2 || "Extra 2";
  const btn3 = opts.extraText3 || "Extra 3";


  res.render('caller',{device:id,appear:true});
});

app.get('/patient/:id', (req, res) => {
  const id = req.params.id;

  res.render('caller',{device:id,appear:false});
});

function findBedByDevice(id) {
  const raw = String(id === undefined || id === null ? '' : id).trim();
  if (!raw) return null;
  const padded = raw.length === 1 ? '0' + raw : raw;
  return settings.find(b => String(b.device) === raw)
      || settings.find(b => String(b.device) === padded)
      || settings.find(b => parseInt(b.device, 10) === parseInt(raw, 10))
      || null;
}

function bedHasRoom(bed) {
  return !!(bed && bed.section !== undefined && bed.section !== null &&
            String(bed.section).trim() !== '');
}

function callingUnitRefusal(res, heading, detail, goodUrl) {
  const link = goodUrl
    ? `<p class="use">Use this address instead:</p>
       <p><a href="${goodUrl}">${goodUrl}</a></p>`
    : `<p class="use">Check the Beds tab in Settings for this device number.</p>`;

  res.status(404).type('html').send(`<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Nurse Calling Unit - not available</title>
<style>
  body { font-family: -apple-system, "Segoe UI", Roboto, Arial, sans-serif;
         background: #eef4fb; color: #16232f; min-height: 100vh; margin: 0;
         display: flex; align-items: center; justify-content: center; padding: 20px; }
  .card { background: #fff; border: 1px solid #dfe7f1; border-top: 6px solid #e0504f;
          border-radius: 20px; padding: 32px; max-width: 460px; text-align: center;
          box-shadow: 0 24px 54px rgba(28,63,166,.14); }
  h1 { font-size: 22px; margin: 0 0 12px; }
  p  { color: #64758a; line-height: 1.55; margin: 0 0 10px; }
  .use { margin-top: 20px; font-weight: 600; color: #16232f; }
  a  { color: #1c3fa6; font-weight: 700; word-break: break-all; }
</style></head>
<body><div class="card">
  <h1>${heading}</h1>
  <p>${detail}</p>
  ${link}
</div></body></html>`);
}

app.get('/bed/:id', (req, res) => {
  const bed = findBedByDevice(req.params.id);

  if (!bed) {
    return callingUnitRefusal(res, 'Bed not found',
      `There is no device "${req.params.id}" in the bed configuration.`, '');
  }
  if (bedHasRoom(bed)) {
    return callingUnitRefusal(res, 'Wrong page for this bed',
      `Device ${bed.device} has a Room/Ward assigned (${bed.section}), so it uses the room page.`,
      `/room/${bed.device}`);
  }

  res.render('bed', { device: bed.device, appear: true });
});

app.get('/room/:id', (req, res) => {
  const bed = findBedByDevice(req.params.id);

  if (!bed) {
    return callingUnitRefusal(res, 'Bed not found',
      `There is no device "${req.params.id}" in the bed configuration.`, '');
  }
  if (!bedHasRoom(bed)) {
    return callingUnitRefusal(res, 'No Room/Ward assigned',
      `Device ${bed.device} has no Room/Ward set on the Beds tab, so it uses the bed page.`,
      `/bed/${bed.device}`);
  }

  res.render('room', { device: bed.device, appear: true });
});

app.put('/emergency/:device', async (req, res) => {
  const device = req.params.device;
  const success = emer(device, { fromMesh: isFromMesh(req) });
  if (success) {
    var bedNo;
    if(settings.find(item => item.device === device)["alternate"]){
      bedNo = settings.find(item => item.device === device)["toilet"]
    }
    else{
      bedNo = settings.find(item => item.device === device)["room"]
    }
    logger.info(`{"type":"emergency","device":"${device}","bed":"${bedNo}"}`);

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

    const message = JSON.stringify({
      type: 'emergency_call',
      deviceId: device,
      deviceName: bedNo,
      unitNo: options.unitNo,
      section: settings.find(item => item.device === device)["section"],
      command:"screen"
    });
    await sendXMPPMessage('nurse@localhost', message);
    logger.debug(`Emergency call XMPP message sent for device ${device}`);

    res.json({ success: true, message: 'Emergency call successful' });
  } else {
    res.status(400).json({ success: false, message: 'Emergency call failed' });
  }
});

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

app.get('/getImages', (req, res) => {
  fs.readdir('static/img', (err, files) => {
    if (err) {
      return res.status(500).json({ error: 'Unable to read images directory' });
    }
    res.json(files);
  });
});

app.post('/addImage', upload.single('image'), (req, res) => {
  if (!req.file) {
    return res.status(400).json({ error: 'No file uploaded' });
  }
  res.json({ message: 'Image uploaded successfully' });
});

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

app.get('/getVoices', (req, res) => {
  fs.readdir('static/voice', (err, files) => {
    if (err) {
      return res.status(500).json({ error: 'Unable to read audio directory' });
    }
    res.json(files);
  });
});

app.post('/addVoice', upload.single('voice'), (req, res) => {
  if (!req.file) {
    return res.status(400).json({ error: 'No file uploaded' });
  }
  res.json({ message: 'Audio uploaded successfully' });
});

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

app.delete('/logs/all', async (req, res) => {
  if (req.userRole !== 'admin') {
    return res.status(403).json({ success: false, message: 'Admin only' });
  }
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
  if (req.userRole !== 'admin') {
    return res.status(403).json({ success: false, message: 'Admin only' });
  }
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

let xmpp;
let xmppRetryMs = 5000;
const XMPP_RETRY_MAX_MS = 5 * 60 * 1000;
let xmppRetryTimer = null;
let xmppErrCount = 0;
let xmppErrLastLogged = 0;
let xmppErrLastMessage = '';

function logXmppError(prefix, err) {
  xmppErrCount++;
  xmppErrLastMessage = (err && err.message) ? err.message : String(err);
  const now = Date.now();
  if (now - xmppErrLastLogged >= 60000) {
    logger.error(`${prefix} ${xmppErrLastMessage} (${xmppErrCount} error(s) in the last minute)`);
    xmppErrLastLogged = now;
    xmppErrCount = 0;
  }
}

function stopXMPP() {
  if (!xmpp) return;
  const old = xmpp;
  xmpp = null;
  try { old.removeAllListeners(); } catch (e) { /* ignore */ }
  try { Promise.resolve(old.stop()).catch(() => {}); } catch (e) { /* ignore */ }
}

function scheduleXMPPRetry() {
  if (xmppRetryTimer) return;
  xmppRetryTimer = setTimeout(() => {
    xmppRetryTimer = null;
    connectXMPP();
  }, xmppRetryMs);
  xmppRetryMs = Math.min(xmppRetryMs * 2, XMPP_RETRY_MAX_MS);
}

function connectXMPP() {
  if(options.enableCentral){
    stopXMPP();
    xmpp = client({
      service: `xmpp://${options.serverIp}:5222`,
      domain: 'localhost',
      username: options.userName,
      password: options.passWord,
      tls: { rejectUnauthorized: false },
    });
    xmpp.start().catch(error => {
      logXmppError('XMPP connection failed:', error);
      scheduleXMPPRetry();
    });
    xmpp.on('online', async () => {
      logger.info('XMPP connection established');
      xmppRetryMs = 5000;
      xmpp.send(xml('presence'));
    });

    xmpp.on('error', (err) => {
      logXmppError('XMPP error:', err);
      scheduleXMPPRetry();
    });

    xmpp.on('stanza', async (stanza) => {
      if (stanza.is('message') && stanza.attrs.type === 'chat') {
        const from = stanza.attrs.from;
        const body = stanza.getChildText('body');
        if (body) {
          console.log(`Incoming XMPP Message from ${from}: ${body}`);
          try {
            const messageInput = JSON.parse(body);
            console.log(messageInput)
            if(messageInput.command){
              console.log("has command")
              let state = 0;
              if(messageInput.type=="reset_call"){
                state = 0;
              }
              if(messageInput.type=="nurse_call"){
                state = 1;
              }
              else if(messageInput.type=="extra1_call"){
                state = 2;
              }
              else if(messageInput.type=="extra2_call"){
                state = 3;
              }
              else if(messageInput.type=="extra3_call"){
                state = 4;
              }
              else if(messageInput.type=="emergency_call"){
                state = 5;
              }
              if(messageInput.command=="screen"){
                console.log("screen command")
                const { TAT, callCount } = await getTATAndCallCount();

                io.emit('deviceUpdate',{
                  bed:messageInput.deviceName,
                  device:messageInput.deviceId,
                  section:messageInput.section,
                  status:state,
                  TAT,
                  callCount
                })
              }
            }
            console.log("XMPP request processed");
          } catch (error) {
            console.error("Error processing XMPP message:", error);
          }
        }
      }
    });
  }
}

const combineData = (message, options) => {
  if (options && options.extraData) {
      let extraData = JSON.parse(options.extraData)
      message = JSON.parse(message)
      console.log(extraData)
      console.log(message)
      return { ...extraData, ...message };
  } else {
      return message;
  }
};

async function sendXMPPMessage(to, message) {
  if(options.enableCentral){
    let combinedData = combineData(message,options);
    console.log(combinedData)
    if (xmpp && xmpp.status === 'online') {
      await xmpp.send(xml('message', { to, type: 'chat' }, xml('body', {}, JSON.stringify(combinedData))));
      console.log("xmpp message sent")
    } else {
      logger.warn('XMPP not connected. Message not sent:', combinedData);
    }
  }
}

const PA_USER = 'digitech';
const PA_UID  = 1000;

const PA_ENV = Object.assign({}, process.env, {
  XDG_RUNTIME_DIR:    `/run/user/${PA_UID}`,
  PULSE_RUNTIME_PATH: `/run/user/${PA_UID}/pulse`,
  LC_ALL: 'C'
});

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

function amixer(args, timeout = 5000) {
  return new Promise((resolve) => {
    execFile('amixer', args, { env: PA_ENV, timeout },
      (err, stdout, stderr) => resolve({
        err, stdout: (stdout || '').trim(), stderr: (stderr || '').trim()
      }));
  });
}

const COMBINE_SINK   = 'ncs_both';
const SPLIT_HDMI_SINK   = 'ncs_hdmi';
const SPLIT_ANALOG_SINK = 'ncs_analog';

let combineModuleId = null;
let splitModuleIds  = [];
let splitPrevProfile = null;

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
      if (m) ports.push({ name: m[1], description: m[2],
                          available: !/not available/i.test(m[3]) });
    }
    return { name: name.trim(), description: description.trim(),
             card: cardIdx, mute, activePort, ports };
  }).filter(s => s.name);
}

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

async function disableStreamRestoreDeviceMemory() {
  const mods = await pactl(['list', 'short', 'modules']);
  if (mods.err) return;
  const line = mods.stdout.split('\n').find(l => /module-stream-restore/.test(l));
  if (!line) return;
  if (/restore_device=false/.test(line)) return;
  const id = line.split('\t')[0];
  await pactl(['unload-module', id]);
  const r = await pactl(['load-module', 'module-stream-restore', 'restore_device=false']);
  if (r.err) logger.error(`[audio] could not disable stream-restore device memory: ${r.stderr || r.err.message}`);
  else       logger.info('[audio] stream-restore device memory disabled');
}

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

const isHdmi   = (s) => /hdmi|iec958|digital/i.test(s);
const isAnalog = (s) => /analog|headphone|jack|3\.5/i.test(s);

let AUDIO_ROUTES = { tv: null, speaker: null };
let AUDIO_MODE = 'none';
const AUDIO_LABELS = {
  tv: 'TV Speaker (HDMI)',
  speaker: 'Normal Speaker (3.5mm)',
  both: 'TV + Speaker together'
};

async function detectAudioSinks() {
  const listed = await pactl(['list', 'sinks']);

  if (listed.err || !listed.stdout) {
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

  const sinks = parseSinkList(listed.stdout).filter(s => s.name !== COMBINE_SINK);
  let tv = null, speaker = null;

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

  if (!tv || !speaker) {
    for (const s of sinks) {
      const hp = s.ports.find(p => isHdmi(p.name));
      const ap = s.ports.find(p => isAnalog(p.name));
      if (!tv && hp)      tv      = { sink: s.name, port: hp.name, card: s.card };
      if (!speaker && ap) speaker = { sink: s.name, port: ap.name, card: s.card };
    }
  }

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

  AUDIO_MODE = 'none';
  await detectAudioSinks();
  return { ok: true };
}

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

async function applyAudioOutput(output) {
  await sinksReady();

  if (output === 'both') {
    const two = await ensureTwoSinks();
    if (!two.ok) return { ok: false, error: two.error };

    const tvSink = AUDIO_ROUTES.tv.sink;
    const spSink = AUDIO_ROUTES.speaker.sink;

    for (const r of [AUDIO_ROUTES.tv, AUDIO_ROUTES.speaker]) {
      if (r.port) await pactl(['set-sink-port', r.sink, r.port]);
      await pactl(['set-sink-mute', r.sink, '0']);
      await pactl(['set-sink-volume', r.sink, '100%']);
    }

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

    await moveAllStreamsTo(COMBINE_SINK);
    logger.info(`[audio] combine sink up over ${tvSink} + ${spSink}`);

    return { ok: true, output, sink: COMBINE_SINK, slaves: [tvSink, spSink] };
  }

  const target = AUDIO_ROUTES[output];
  if (!target) {
    return { ok: false, error: `No "${output}" output found on this device. Open /audio-output/debug to see what the Pi is offering.` };
  }

  if (AUDIO_MODE === 'alsa') {
    const r = await amixer(['-c', '0', 'cset', 'numid=3', String(target.alsa)]);
    if (r.err) return { ok: false, error: r.stderr || r.err.message };
    return { ok: true, output, sink: `alsa:numid=3=${target.alsa}` };
  }

  await unloadCombine();

  if (target.port) {
    const r = await pactl(['set-sink-port', target.sink, target.port]);
    if (r.err) logger.error(`[audio] set-sink-port failed: ${r.stderr || r.err.message}`);
  }

  const setRes = await pactl(['set-default-sink', target.sink]);
  if (setRes.err && !target.port) {
    logger.error(`[audio] set-default-sink failed: ${setRes.stderr || setRes.err.message}`);
    return { ok: false, error: setRes.stderr || setRes.err.message };
  }

  await pactl(['set-sink-mute', target.sink, '0']);
  await pactl(['set-sink-volume', target.sink, '100%']);

  await disableStreamRestoreDeviceMemory();

  await moveAllStreamsTo(target.sink);

  return { ok: true, output, sink: target.sink, port: target.port || null };
}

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
    available: {
      tv:      !!AUDIO_ROUTES.tv,
      speaker: !!AUDIO_ROUTES.speaker,
      both:    await bothIsPossible()
    }
  });
});

app.put('/audio-output', async (req, res) => {
  const output = String((req.body && req.body.output) || '').toLowerCase();
  if (!VALID_OUTPUTS.includes(output)) {
    return res.status(400).json({ ok: false, error: 'output must be "tv", "speaker" or "both"' });
  }

  const r = await applyAudioOutput(output);
  if (!r.ok) return res.status(500).json({ ok: false, error: r.error });

  try {
    await redisClient.set('audioOutput', output);
  } catch (e) {
    logger.error(`[audio] could not persist audioOutput: ${e.message}`);
  }

  logger.info(`{"type":"audioOutput","output":"${output}","sink":"${r.sink}","mode":"${AUDIO_MODE}"}`);
  io.emit('audioOutputChanged', { output, sink: r.sink });

  setTimeout(() => {
    moveAllStreamsTo(r.sink, 3, 500)
      .catch(e => logger.error(`[audio] late sweep failed: ${e.message}`));
  }, 1200);

  res.json({ ok: true, output, sink: r.sink, port: r.port, slaves: r.slaves, mode: AUDIO_MODE });
});

app.put('/audio-output/detect', async (req, res) => {
  AUDIO_MODE = 'none';
  await detectAudioSinks();
  const cur = await getCurrentAudioOutput();
  res.json({ ok: true, mode: AUDIO_MODE, routes: AUDIO_ROUTES, current: cur.output });
});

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

async function restoreAudioOutput() {
  try {
    combineModuleId = null;
    splitModuleIds = [];
    splitPrevProfile = null;

    await disableStreamRestoreDeviceMemory();

    AUDIO_MODE = 'none';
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

const DAILY_CLEANUP = {
  enabled: true,
  resetCounters: true,
  reboot: false
};

async function runDailyCleanup() {
  logger.info('{"type":"dailyCleanup","stage":"start"}');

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

  if (DAILY_CLEANUP.resetCounters) {
    try {
      await redisClient.set('TAT', '0');
      await redisClient.set('callCount', '0');
      await redisClient.set('callCountResetMonth', dayjs().format('YYYY-MM'));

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

app.put('/cleanup/run', async (req, res) => {
  if (req.userRole !== 'admin') {
    return res.status(403).json({ error: 'Admin only' });
  }
  await runDailyCleanup();
  res.json({ success: true, message: 'Cleanup run manually' });
});

const PORT = 8001;
server.listen(PORT, '0.0.0.0', async () => {
  await cleanupOnStartup();
  startDailyCleanupWatcher();

  startReminderEngine();

  try {
    await loadData();
    resetAll();
    await saveData();
  } catch (e) {
    logger.error(`[startup] could not load or save data: ${e.message}`);
  }

  logger.info(`restart`);
  connectXMPP();
  await restoreAudioOutput();
});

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

setInterval(() => {
  if (reloadCount > 0) {
    logger.info(`{"type":"connections","count":${reloadCount},"periodMins":60}`);
    reloadCount = 0;
  }
}, 60 * 60 * 1000);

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
  try { if (xmpp) await xmpp.stop(); } catch (e) { /* ignore */ }
  process.exit(0);
});

console.log(`Server is running on port ${PORT}`);