require('dotenv').config();
const express = require('express');
const cors = require('cors');
const { Pool } = require('pg');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const { v4: uuid } = require('uuid');
const ExcelJS = require('exceljs');

const app = express();
const PORT = process.env.PORT || 7001;
const HOST = process.env.HOST || '0.0.0.0';
const JWT_SECRET = process.env.JWT_SECRET || 'change-me-in-prod';
const DEFAULT_ALLOWED_NETWORKS = (process.env.ALLOWED_SSIDS || '')
  .split(',')
  .map((n) => n.trim())
  .filter((n) => n.length > 0);
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
});

app.use(cors());
app.use(express.json());

app.get('/health', (_req, res) => {
  res.json({ ok: true, status: 'healthy' });
});

app.get('/public/users', async (_req, res) => {
  const result = await pool.query('select id, username, name, role, team, target_hours from users where active = true order by name');
  res.json({ users: result.rows });
});

async function ensureSettingsTable() {
  await pool.query('create table if not exists settings (key text primary key, value jsonb not null)');
}

async function getNetworkPolicy() {
  await ensureSettingsTable();
  const result = await pool.query('select value from settings where key = $1', ['network_policy']);
  if (result.rows.length) {
    const value = result.rows[0].value || {};
    const allowed = Array.isArray(value.allowedNetworks) ? value.allowedNetworks : [];
    return { allowedNetworks: allowed.map((n) => String(n).trim()).filter((n) => n.length > 0) };
  }
  return { allowedNetworks: DEFAULT_ALLOWED_NETWORKS };
}

async function setNetworkPolicy(allowedNetworks) {
  await ensureSettingsTable();
  const cleaned = allowedNetworks.map((n) => String(n).trim()).filter((n) => n.length > 0);
  await pool.query(
    `insert into settings (key, value) values ($1, $2)
     on conflict (key) do update set value = excluded.value`,
    ['network_policy', { allowedNetworks: cleaned }],
  );
  return cleaned;
}

app.get('/public/network-policy', async (_req, res) => {
  const policy = await getNetworkPolicy();
  res.json(policy);
});

app.get('/api/network-policy', auth(), async (_req, res) => {
  const policy = await getNetworkPolicy();
  res.json(policy);
});

app.put('/api/network-policy', auth(['admin']), async (req, res) => {
  const body = req.body || {};
  if (!Array.isArray(body.allowedNetworks)) {
    return res.status(400).json({ error: 'allowedNetworks must be an array of SSIDs' });
  }
  const cleaned = await setNetworkPolicy(body.allowedNetworks);
  await logAudit({ actorId: req.user.sub, action: 'network-policy:update', targetId: null, meta: { allowedNetworks: cleaned } });
  res.json({ allowedNetworks: cleaned });
});

app.get('/api/audit', auth(['admin']), async (req, res) => {
  const limit = Math.min(parseInt(req.query.limit, 10) || 100, 500);
  const from = req.query.start ? new Date(req.query.start) : null;
  const to = req.query.end ? new Date(req.query.end) : null;
  const clauses = [];
  const params = [];
  if (from) {
    clauses.push(`a.created_at >= $${params.length + 1}`);
    params.push(from.toISOString());
  }
  if (to) {
    clauses.push(`a.created_at <= $${params.length + 1}`);
    params.push(to.toISOString());
  }
  const where = clauses.length ? `where ${clauses.join(' and ')}` : '';
  const result = await pool.query(
    `select a.id, a.actor_id, a.action, a.target_id, a.meta, a.created_at,
            u.name as actor_name, u.username as actor_username,
            tu.name as target_name, tu.username as target_username
     from audit_log a
     left join users u on u.id = a.actor_id
     left join users tu on tu.id = a.target_id
     ${where}
     order by a.created_at desc
     limit $${params.length + 1}`,
    [...params, limit],
  );
  res.json({ logs: result.rows });
});

function signToken(user, session) {
  return jwt.sign(
    { sub: user.id, role: user.role, team: user.team, sid: session.id, device: session.device_id },
    JWT_SECRET,
    { expiresIn: '12h' },
  );
}

async function findUser(id) {
  const result = await pool.query('select id, username, name, role, team, active, pin_hash, target_hours from users where id = $1', [id]);
  return result.rows[0];
}

async function findUserByUsername(username) {
  const result = await pool.query('select id, username, name, role, team, active, pin_hash, target_hours from users where username = $1', [username]);
  return result.rows[0];
}

async function activeSession(userId) {
  const result = await pool.query('select * from sessions where user_id = $1 and revoked_at is null order by created_at desc limit 1', [userId]);
  return result.rows[0];
}

async function validateSession(sessionId) {
  const result = await pool.query('select * from sessions where id = $1 and revoked_at is null', [sessionId]);
  return result.rows[0];
}

function auth(requiredRoles = []) {
  return async (req, res, next) => {
    const header = req.headers.authorization || '';
    const tokenFromHeader = header.startsWith('Bearer ') ? header.slice(7) : null;
    const token = tokenFromHeader || req.query.token;
    if (!token) return res.status(401).json({ error: 'missing token' });
    try {
      const decoded = jwt.verify(token, JWT_SECRET);
      if (decoded.sid) {
        const session = await validateSession(decoded.sid);
        if (!session) return res.status(401).json({ error: 'session revoked' });
      }
      req.user = decoded;
      if (requiredRoles.length && !requiredRoles.includes(decoded.role)) {
        return res.status(403).json({ error: 'forbidden' });
      }
      next();
    } catch (err) {
      return res.status(401).json({ error: 'invalid token' });
    }
  };
}

async function logAudit({ actorId, action, targetId, meta = {} }) {
  await pool.query(
    'insert into audit_log (id, actor_id, action, target_id, meta) values ($1, $2, $3, $4, $5)',
    [uuid(), actorId, action, targetId, meta],
  );
}

async function closeStalePunches() {
  const startOfToday = new Date();
  startOfToday.setHours(0, 0, 0, 0);
  const result = await pool.query(
    `select user_id, occurred_at, type from punches
     where id in (
       select distinct on (user_id) id from punches order by user_id, occurred_at desc
     ) and type = 'clockIn' and occurred_at < $1`,
    [startOfToday.toISOString()],
  );
  for (const row of result.rows) {
    const occurredAt = new Date(row.occurred_at);
    const endOfDay = new Date(occurredAt);
    endOfDay.setHours(23, 59, 59, 0);
    await pool.query(
      'insert into punches (id, user_id, occurred_at, type, source, created_by) values ($1, $2, $3, $4, $5, $6)',
      [uuid(), row.user_id, endOfDay.toISOString(), 'clockOut', 'system', null],
    );
    await logAudit({ actorId: 'system', action: 'punch:auto-clockout', targetId: row.user_id, meta: { from: row.occurred_at, to: endOfDay.toISOString() } });
  }
}

app.post('/api/auth/login', async (req, res) => {
  const { username, password, deviceId } = req.body || {};
  if (!username || !password || !deviceId) return res.status(400).json({ error: 'username, password, and deviceId are required' });
  try {
    const user = await findUserByUsername(username);
    if (!user || !user.active) return res.status(401).json({ error: 'invalid credentials' });
    const ok = await bcrypt.compare(password, user.pin_hash);
    if (!ok) return res.status(401).json({ error: 'invalid credentials' });

    // Admins bypass approval queue but still enforce single device by revoking old sessions.
    if (user.role === 'admin') {
      const currentSession = await activeSession(user.id);
      if (currentSession && currentSession.device_id === deviceId) {
        const token = signToken(user, currentSession);
        delete user.pin_hash;
        await logAudit({ actorId: user.id, action: 'auth:login', targetId: user.id, meta: { deviceId } });
        return res.json({ token, user, sessionId: currentSession.id });
      }
      await pool.query('update sessions set revoked_at = now(), revoked_by = $1 where user_id = $2 and revoked_at is null', [
        user.id,
        user.id,
      ]);
      const sessionId = uuid();
      await pool.query(
        'insert into sessions (id, user_id, device_id, approved_by) values ($1,$2,$3,$4)',
        [sessionId, user.id, deviceId, user.id],
      );
      const session = await pool.query('select * from sessions where id = $1', [sessionId]);
      const token = signToken(user, session.rows[0]);
      delete user.pin_hash;
      await logAudit({ actorId: user.id, action: 'auth:login', targetId: user.id, meta: { deviceId } });
      return res.json({ token, user, sessionId });
    }

    const currentSession = await activeSession(user.id);
    if (currentSession) {
      if (currentSession.device_id !== deviceId) {
        return res.status(403).json({ error: 'already logged in on another device' });
      }
      const token = signToken(user, currentSession);
      delete user.pin_hash;
      return res.json({ token, user, sessionId: currentSession.id });
    }

    const approved = await pool.query(
      `select * from login_requests
       where user_id = $1 and device_id = $2 and status = 'approved' and used = false
       order by created_at desc limit 1`,
      [user.id, deviceId],
    );
    if (approved.rows.length === 0) {
      const pending = await pool.query(
        'select * from login_requests where user_id = $1 and device_id = $2 and status = $3 order by created_at desc limit 1',
        [user.id, deviceId, 'pending'],
      );
      if (pending.rows.length === 0) {
        await pool.query(
          'insert into login_requests (id, user_id, device_id, status) values ($1,$2,$3,$4)',
          [uuid(), user.id, deviceId, 'pending'],
        );
      }
      return res.status(403).json({ error: 'pending admin approval for this device' });
    }

    const request = approved.rows[0];
    // ensure no stray active session
    await pool.query('update sessions set revoked_at = now(), revoked_by = $1 where user_id = $2 and revoked_at is null', [
      request.acted_by || user.id,
      user.id,
    ]);
    const sessionId = uuid();
    await pool.query(
      'insert into sessions (id, user_id, device_id, approved_by) values ($1,$2,$3,$4)',
      [sessionId, user.id, deviceId, request.acted_by],
    );
    await pool.query('update login_requests set used = true where id = $1', [request.id]);
  const session = await pool.query('select * from sessions where id = $1', [sessionId]);
  const token = signToken(user, session.rows[0]);
  delete user.pin_hash;
  await logAudit({ actorId: user.id, action: 'auth:login', targetId: user.id, meta: { deviceId } });
  res.json({ token, user, sessionId });
} catch (err) {
    console.error(err);
    res.status(500).json({ error: 'login failed' });
  }
});

app.get('/api/me', auth(), async (req, res) => {
  const user = await findUser(req.user.sub);
  if (!user) return res.status(404).json({ error: 'not found' });
  delete user.pin_hash;
  res.json({ user });
});

app.post('/api/auth/logout', auth(), async (req, res) => {
  const sessionId = req.user.sid;
  if (!sessionId) return res.status(400).json({ error: 'no session id' });
  await pool.query('update sessions set revoked_at = $1 where id = $2', [new Date().toISOString(), sessionId]);
  await logAudit({ actorId: req.user.sub, action: 'logout', targetId: req.user.sub });
  res.json({ ok: true });
});

app.get('/api/users', auth(['admin']), async (_req, res) => {
  const result = await pool.query('select id, username, name, role, team, active, target_hours from users order by name');
  res.json({ users: result.rows });
});

app.post('/api/users', auth(['admin']), async (req, res) => {
  const { username, name, password, role, team, targetHours } = req.body || {};
  if (!username || !name || !password || !role) return res.status(400).json({ error: 'username, name, password, role required' });
  if (!['admin', 'manager', 'worker'].includes(role)) return res.status(400).json({ error: 'invalid role' });
  const hash = await bcrypt.hash(password, 10);
  try {
    await pool.query(
      `insert into users (id, username, name, role, team, active, pin_hash, target_hours)
       values ($1,$2,$3,$4,$5,true,$6,$7)`,
      [uuid(), username, name, role, team || null, hash, targetHours ?? null],
    );
    await logAudit({ actorId: req.user.sub, action: 'user:create', targetId: username, meta: { role, team } });
    res.json({ ok: true });
  } catch (err) {
    if (err.code === '23505') return res.status(400).json({ error: 'username already exists' });
    console.error(err);
    res.status(500).json({ error: 'create user failed' });
  }
});

app.patch('/api/users/:id', auth(['admin']), async (req, res) => {
  const { username, name, role, team, active, targetHours } = req.body || {};
  const updates = [];
  const values = [];
  if (username !== undefined) {
    updates.push(`username = $${updates.length + 1}`);
    values.push(username);
  }
  if (name !== undefined) {
    updates.push(`name = $${updates.length + 1}`);
    values.push(name);
  }
  if (role !== undefined) {
    if (!['admin', 'manager', 'worker'].includes(role)) return res.status(400).json({ error: 'invalid role' });
    updates.push(`role = $${updates.length + 1}`);
    values.push(role);
  }
  if (team !== undefined) {
    updates.push(`team = $${updates.length + 1}`);
    values.push(team || null);
  }
  if (active !== undefined) {
    updates.push(`active = $${updates.length + 1}`);
    values.push(Boolean(active));
  }
  if (targetHours !== undefined) {
    updates.push(`target_hours = $${updates.length + 1}`);
    values.push(targetHours || null);
  }
  if (updates.length === 0) return res.status(400).json({ error: 'no fields to update' });
  values.push(req.params.id);
  const sql = `update users set ${updates.join(', ')} where id = $${updates.length + 1}`;
  try {
    await pool.query(sql, values);
    const updated = await findUser(req.params.id);
    await logAudit({ actorId: req.user.sub, action: 'user:update', targetId: req.params.id, meta: { username, name, role, team, active, targetHours } });
    res.json({ user: updated });
  } catch (err) {
    if (err.code === '23505') return res.status(400).json({ error: 'username already exists' });
    console.error(err);
    res.status(500).json({ error: 'update user failed' });
  }
});

app.delete('/api/users/:id', auth(['admin']), async (req, res) => {
  const id = req.params.id;
  try {
    // Null out referencing FKs to allow deletion
    await pool.query('update punches set created_by = null where created_by = $1', [id]);
    await pool.query('update corrections set created_by = null, acted_by = null where created_by = $1 or acted_by = $1', [id]);
    await pool.query('update login_requests set acted_by = null where acted_by = $1', [id]);
    await pool.query('update sessions set revoked_by = null, approved_by = null where revoked_by = $1 or approved_by = $1', [id]);
    await pool.query('update audit_log set actor_id = null where actor_id = $1', [id]);
    await pool.query('delete from users where id = $1', [id]);
    await logAudit({ actorId: req.user.sub, action: 'user:delete', targetId: id });
    res.json({ ok: true });
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'failed to delete user' });
  }
});

app.post('/api/users/:id/password', auth(['admin']), async (req, res) => {
  const { password } = req.body || {};
  if (!password) return res.status(400).json({ error: 'password required' });
  const hash = await bcrypt.hash(password, 10);
  await pool.query('update users set pin_hash = $1 where id = $2', [hash, req.params.id]);
  await logAudit({ actorId: req.user.sub, action: 'user:password', targetId: req.params.id });
  res.json({ ok: true });
});

app.get('/api/team', auth(['admin', 'manager']), async (req, res) => {
  const team = req.user.role === 'admin' ? req.query.team : req.user.team;
  if (!team) return res.json({ users: [] });
  const result = await pool.query(
    'select id, username, name, role, team, active, target_hours from users where team = $1 and active = true order by name',
    [team],
  );
  res.json({ users: result.rows });
});

app.get('/api/punches', auth(), async (req, res) => {
  const { userId, start, end } = req.query;
  const actor = req.user;
  await closeStalePunches();
  let query = 'select * from punches';
  const params = [];
  const clauses = [];
  if (userId) {
    clauses.push(`user_id = $${params.length + 1}`);
    params.push(userId);
  }
  if (actor.role === 'manager') {
    clauses.push(`user_id in (select id from users where team = $${params.length + 1})`);
    params.push(actor.team);
  } else if (actor.role === 'worker') {
    clauses.push(`user_id = $${params.length + 1}`);
    params.push(actor.sub);
  }
  if (start && end) {
    clauses.push(`occurred_at between $${params.length + 1} and $${params.length + 2}`);
    params.push(new Date(start).toISOString(), new Date(end).toISOString());
  } else {
    // Default to today to avoid huge datasets; admin can fetch arbitrary dates via start/end.
    const today = new Date();
    const from = new Date(today.getFullYear(), today.getMonth(), today.getDate());
    const to = new Date(from);
    to.setDate(to.getDate() + 1);
    clauses.push(`occurred_at between $${params.length + 1} and $${params.length + 2}`);
    params.push(from.toISOString(), to.toISOString());
  }
  if (clauses.length) query += ' where ' + clauses.join(' and ');
  query += ' order by occurred_at desc limit 200';
  const result = await pool.query(query, params);
  res.json({ punches: result.rows });
});

app.post('/api/punches', auth(), async (req, res) => {
  const actor = req.user;
  const { targetUserId, type, occurredAt } = req.body || {};
  const networkNameRaw = (req.body?.networkName || '').replace(/"/g, '').trim();
  const targetId = targetUserId || actor.sub;
  if (actor.role === 'worker' && targetId !== actor.sub) {
    return res.status(403).json({ error: 'workers can only punch for themselves' });
  }
  if (actor.role === 'manager' && occurredAt) {
    const requestedDay = new Date(occurredAt);
    const today = new Date();
    if (
      requestedDay.getFullYear() !== today.getFullYear() ||
      requestedDay.getMonth() !== today.getMonth() ||
      requestedDay.getDate() !== today.getDate()
    ) {
      return res.status(403).json({ error: 'managers can only add punches for today' });
    }
  }
  if (actor.role === 'manager' && actor.team) {
    const target = await findUser(targetId);
    if (!target || target.team !== actor.team) return res.status(403).json({ error: 'outside your team' });
  }
  const lastResult = await pool.query(
    'select type from punches where user_id = $1 order by occurred_at desc limit 1',
    [targetId],
  );
  const lastType = lastResult.rows[0]?.type;
  const nextType = type || (lastType === 'clockIn' ? 'clockOut' : 'clockIn');
  if (!type && lastType === nextType) {
    return res.status(400).json({ error: 'duplicate punch' });
  }

  if (actor.role !== 'admin') {
    const policy = await getNetworkPolicy();
    if (policy.allowedNetworks.length) {
      const normalized = networkNameRaw.toLowerCase();
      const allowed = policy.allowedNetworks.some((n) => n.toLowerCase() === normalized);
      if (!networkNameRaw) {
        return res.status(403).json({ error: 'network required', details: 'Missing Wi-Fi name.' });
      }
      if (!allowed) {
        return res.status(403).json({
          error: 'network not allowed',
          details: `Current network "${networkNameRaw}" is not in allowed list.`,
        });
      }
    }
  }

  const id = uuid();
  const now = occurredAt ? new Date(occurredAt) : new Date();
  await pool.query(
    'insert into punches (id, user_id, occurred_at, type, source, created_by) values ($1, $2, $3, $4, $5, $6)',
    [id, targetId, now.toISOString(), nextType, req.body?.source || 'kiosk', actor.sub],
  );
  await logAudit({ actorId: actor.sub, action: 'punch', targetId, meta: { nextType, networkName: networkNameRaw || undefined } });
  res.json({ punch: { id, user_id: targetId, occurred_at: now.toISOString(), type: nextType, source: req.body?.source || 'kiosk' } });
});

app.patch('/api/punches/:id', auth(['admin', 'manager']), async (req, res) => {
  const actor = req.user;
  const { occurredAt, type } = req.body || {};
  if (!occurredAt && !type) return res.status(400).json({ error: 'occurredAt or type required' });
  const id = req.params.id;
  const existing = await pool.query('select user_id, occurred_at, type from punches where id = $1', [id]);
  if (existing.rows.length === 0) return res.status(404).json({ error: 'not found' });
  const current = existing.rows[0];
  const targetId = current.user_id;
  if (actor.role === 'manager') {
    const target = await findUser(targetId);
    if (!target || target.team !== actor.team || target.role === 'manager' || target.role === 'admin') {
      return res.status(403).json({ error: 'outside your team' });
    }
  }
  const updates = [];
  const params = [];
  const changes = {};
  if (occurredAt) {
    const iso = new Date(occurredAt).toISOString();
    updates.push(`occurred_at = $${updates.length + 1}`);
    params.push(iso);
    changes.occurredAt = { from: current.occurred_at, to: iso };
  }
  if (type) {
    updates.push(`type = $${updates.length + 1}`);
    params.push(type);
    changes.type = { from: current.type, to: type };
  }
  params.push(id);
  const sql = `update punches set ${updates.join(', ')} where id = $${updates.length + 1}`;
  await pool.query(sql, params);
  await logAudit({ actorId: actor.sub, action: 'punch:update', targetId, meta: { punchId: id, changes } });
  res.json({ ok: true });
});

app.delete('/api/punches/:id', auth(['admin', 'manager']), async (req, res) => {
  const actor = req.user;
  const id = req.params.id;
  const existing = await pool.query('select user_id from punches where id = $1', [id]);
  if (existing.rows.length === 0) return res.status(404).json({ error: 'not found' });
  const targetId = existing.rows[0].user_id;
  if (actor.role === 'manager') {
    const target = await findUser(targetId);
    if (!target || target.team !== actor.team || target.role === 'manager' || target.role === 'admin') {
      return res.status(403).json({ error: 'outside your team' });
    }
  }
  await pool.query('delete from punches where id = $1', [id]);
  await logAudit({ actorId: actor.sub, action: 'punch:delete', targetId, meta: { punchId: id } });
  res.json({ ok: true });
});

app.get('/api/corrections', auth(), async (req, res) => {
  const actor = req.user;
  const { status } = req.query;
  const clauses = [];
  const params = [];
  if (status) {
    clauses.push(`status = $${params.length + 1}`);
    params.push(status);
  }
  if (actor.role === 'manager') {
    clauses.push(`user_id in (select id from users where team = $${params.length + 1})`);
    params.push(actor.team);
  } else if (actor.role === 'worker') {
    clauses.push(`user_id = $${params.length + 1}`);
    params.push(actor.sub);
  }
  let query = 'select * from corrections';
  if (clauses.length) query += ' where ' + clauses.join(' and ');
  query += ' order by created_at desc limit 100';
  const result = await pool.query(query, params);
  res.json({ corrections: result.rows });
});

app.post('/api/corrections', auth(), async (req, res) => {
  const actor = req.user;
  const { userId, note, suggestedIn, suggestedOut } = req.body || {};
  const targetId = userId || actor.sub;
  if (actor.role === 'worker' && targetId !== actor.sub) {
    return res.status(403).json({ error: 'workers can only request for themselves' });
  }
  if (actor.role === 'manager' && actor.team) {
    const target = await findUser(targetId);
    if (!target || target.team !== actor.team) return res.status(403).json({ error: 'outside your team' });
  }
  const id = uuid();
  await pool.query(
    'insert into corrections (id, user_id, note, suggested_in, suggested_out, status, created_at, created_by) values ($1,$2,$3,$4,$5,$6,$7,$8)',
    [id, targetId, note || '', suggestedIn || null, suggestedOut || null, 'pending', new Date().toISOString(), actor.sub],
  );
  await logAudit({ actorId: actor.sub, action: 'correction:create', targetId, meta: { note } });
  res.json({ correction: { id, user_id: targetId, note, suggested_in: suggestedIn, suggested_out: suggestedOut, status: 'pending' } });
});

app.post('/api/corrections/:id/act', auth(['admin', 'manager']), async (req, res) => {
  const actor = req.user;
  const { status } = req.body || {};
  if (!['approved', 'rejected'].includes(status)) return res.status(400).json({ error: 'status required' });
  const id = req.params.id;
  const correction = await pool.query('select * from corrections where id = $1', [id]);
  const row = correction.rows[0];
  if (!row) return res.status(404).json({ error: 'not found' });
  if (actor.role === 'manager') {
    const target = await findUser(row.user_id);
    if (!target || target.team !== actor.team) return res.status(403).json({ error: 'outside your team' });
    if (row.user_id === actor.sub) return res.status(403).json({ error: 'manager cannot approve their own' });
  }
  await pool.query(
    'update corrections set status = $1, acted_by = $2, acted_at = $3 where id = $4',
    [status, actor.sub, new Date().toISOString(), id],
  );
  await logAudit({ actorId: actor.sub, action: 'correction:act', targetId: row.user_id, meta: { status } });
  res.json({ ok: true });
});

app.get('/api/login-requests', auth(['admin']), async (req, res) => {
  const status = req.query.status || 'pending';
  const result = await pool.query(
    'select * from login_requests where status = $1 and used = false order by created_at asc',
    [status],
  );
  res.json({ loginRequests: result.rows });
});

app.post('/api/login-requests/:id/act', auth(['admin']), async (req, res) => {
  const { status } = req.body || {};
  if (!['approved', 'rejected'].includes(status)) return res.status(400).json({ error: 'status required' });
  const id = req.params.id;
  const record = await pool.query('select * from login_requests where id = $1', [id]);
  if (record.rows.length === 0) return res.status(404).json({ error: 'not found' });
  await pool.query(
    'update login_requests set status = $1, acted_by = $2, acted_at = $3 where id = $4',
    [status, req.user.sub, new Date().toISOString(), id],
  );
  await logAudit({ actorId: req.user.sub, action: 'login-request:act', targetId: record.rows[0].user_id, meta: { status } });
  res.json({ ok: true });
});

app.post('/api/sessions/:id/revoke', auth(['admin']), async (req, res) => {
  const id = req.params.id;
  await pool.query('update sessions set revoked_at = $1, revoked_by = $2 where id = $3', [
    new Date().toISOString(),
    req.user.sub,
    id,
  ]);
  res.json({ ok: true });
});

app.get('/api/holidays', auth(), async (_req, res) => {
  const result = await pool.query('select * from holidays order by day');
  res.json({ holidays: result.rows });
});

app.post('/api/holidays', auth(['admin']), async (req, res) => {
  const { day, label } = req.body || {};
  if (!day || !label) return res.status(400).json({ error: 'day and label required' });
  const id = uuid();
  await pool.query('insert into holidays (id, day, label) values ($1,$2,$3)', [id, day, label]);
  await logAudit({ actorId: req.user.sub, action: 'holiday:create', targetId: id, meta: { day, label } });
  res.json({ holiday: { id, day, label } });
});

app.patch('/api/holidays/:id', auth(['admin']), async (req, res) => {
  const { day, label } = req.body || {};
  await pool.query('update holidays set day = coalesce($1, day), label = coalesce($2, label) where id = $3', [
    day || null,
    label || null,
    req.params.id,
  ]);
  await logAudit({ actorId: req.user.sub, action: 'holiday:update', targetId: req.params.id, meta: { day, label } });
  res.json({ ok: true });
});

app.delete('/api/holidays/:id', auth(['admin']), async (req, res) => {
  await pool.query('delete from holidays where id = $1', [req.params.id]);
  await logAudit({ actorId: req.user.sub, action: 'holiday:delete', targetId: req.params.id });
  res.json({ ok: true });
});

function computeTotalHours(rows) {
  let totalHours = 0;
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].type !== 'clockIn') continue;
    const out = rows.slice(i + 1).find((p) => p.type === 'clockOut');
    if (out) {
      const inTime = new Date(rows[i].occurred_at);
      const outTime = new Date(out.occurred_at);
      totalHours += (outTime - inTime) / (1000 * 60 * 60);
    }
  }
  return totalHours;
}

function summarizeByDay(rows) {
  const days = new Map();
  rows.forEach((row) => {
    const dt = new Date(row.occurred_at);
    const dayKey = formatLocalDate(dt);
    if (!days.has(dayKey)) days.set(dayKey, []);
    days.get(dayKey).push({ ...row, dt });
  });
  const summaries = [];
  for (const [date, punches] of days.entries()) {
    punches.sort((a, b) => a.dt - b.dt);
    let hours = 0;
    for (let i = 0; i < punches.length; i++) {
      if (punches[i].type !== 'clockIn') continue;
      const out = punches.slice(i + 1).find((p) => p.type === 'clockOut');
      if (out) hours += (out.dt - punches[i].dt) / (1000 * 60 * 60);
    }
    const ins = punches.filter((p) => p.type === 'clockIn').map((p) => formatLocalTime(p.dt).slice(0, 5));
    const outs = punches.filter((p) => p.type === 'clockOut').map((p) => formatLocalTime(p.dt).slice(0, 5));
    summaries.push({ date, ins, outs, hours: Number(hours.toFixed(2)) });
  }
  summaries.sort((a, b) => a.date.localeCompare(b.date));
  return summaries;
}

function formatLocalDate(dt) {
  const year = dt.getFullYear();
  const month = String(dt.getMonth() + 1).padStart(2, '0');
  const day = String(dt.getDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

function formatLocalTime(dt) {
  const hours = String(dt.getHours()).padStart(2, '0');
  const minutes = String(dt.getMinutes()).padStart(2, '0');
  const seconds = String(dt.getSeconds()).padStart(2, '0');
  return `${hours}:${minutes}:${seconds}`;
}

async function fetchPunchesForExport(userId, startDate, endDate) {
  const punchesResult = await pool.query(
    `select occurred_at, type, source from punches
     where user_id = $1 and occurred_at between $2 and $3
     order by occurred_at asc`,
    [userId, startDate.toISOString(), endDate.toISOString()],
  );
  return punchesResult.rows;
}

app.get('/api/export', auth(), async (req, res) => {
  const actor = req.user;
  const { userId, start, end } = req.query;
  if (!start || !end) return res.status(400).json({ error: 'start and end required (ISO strings)' });
  const startDate = new Date(start);
  const endDate = new Date(end);

  let targetUserId = userId;
  if (actor.role === 'worker') {
    targetUserId = actor.sub;
  } else if (!targetUserId) {
    return res.status(400).json({ error: 'userId required for export' });
  }

  const user = await findUser(targetUserId);
  if (!user) return res.status(404).json({ error: 'user not found' });
  if (actor.role === 'manager' && user.team !== actor.team) {
    return res.status(403).json({ error: 'outside your team' });
  }

  await closeStalePunches();
  const punchesResult = await fetchPunchesForExport(targetUserId, startDate, endDate);

  const lines = ['date,time,type,source'];
  punchesResult.forEach((row) => {
    const dt = new Date(row.occurred_at);
    const date = formatLocalDate(dt);
    const time = formatLocalTime(dt);
    lines.push(`${date},${time},${row.type},${row.source}`);
  });

  const totalHours = computeTotalHours(punchesResult);

  res.json({ csv: lines.join('\n'), totalHours, targetHours: user.target_hours });
});

app.get('/api/export/xlsx', auth(), async (req, res) => {
  try {
    const actor = req.user;
    const { userId, start, end } = req.query;
    if (!start || !end) return res.status(400).json({ error: 'start and end required (ISO strings)' });
    const startDate = new Date(start);
    const endDate = new Date(end);
    let targetUserId = userId;
    if (actor.role === 'worker') {
      targetUserId = actor.sub;
    } else if (!targetUserId) {
      return res.status(400).json({ error: 'userId required for export' });
    }
    const user = await findUser(targetUserId);
    if (!user) return res.status(404).json({ error: 'user not found' });
    if (actor.role === 'manager' && user.team !== actor.team) {
      return res.status(403).json({ error: 'outside your team' });
    }

    await closeStalePunches();
    const punches = await fetchPunchesForExport(targetUserId, startDate, endDate);
    const workbook = new ExcelJS.Workbook();
    const sheet = workbook.addWorksheet('Attendance', { views: [{ state: 'frozen', ySplit: 1 }] });
    sheet.columns = [
      { header: 'Date', key: 'date', width: 14 },
      { header: 'Clock-ins', key: 'ins', width: 26 },
      { header: 'Clock-outs', key: 'outs', width: 26 },
      { header: 'Hours', key: 'hours', width: 12 },
    ];
    const headerRow = sheet.getRow(1);
    headerRow.font = { bold: true, color: { argb: 'FFFFFFFF' } };
    headerRow.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF1F8A70' } };
    headerRow.alignment = { horizontal: 'center' };

    const summaries = summarizeByDay(punches);
    summaries.forEach((day) => {
      sheet.addRow({
        date: day.date,
        ins: day.ins.join(', '),
        outs: day.outs.join(', '),
        hours: day.hours,
      });
    });
    const totalHours = computeTotalHours(punches);
    sheet.addRow([]);
    const totals = sheet.addRow(['Total Hours', '', '', totalHours]);
    totals.font = { bold: true };
    totals.getCell(4).numFmt = '0.00';
    sheet.getColumn(1).alignment = { horizontal: 'left' };
    sheet.getColumn(2).alignment = { horizontal: 'left' };
    sheet.getColumn(3).alignment = { horizontal: 'left' };
    sheet.getColumn(4).alignment = { horizontal: 'center' };

    const buffer = await workbook.xlsx.writeBuffer();
    res.header('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    res.header(
      'Content-Disposition',
      `attachment; filename="${user.username || 'user'}-${startDate.toISOString().slice(0, 10)}-${endDate.toISOString().slice(0, 10)}.xlsx"`,
    );
    res.send(buffer);
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'server error' });
  }
});

app.use((err, _req, res, _next) => {
  console.error(err);
  res.status(500).json({ error: 'server error' });
});

app.listen(PORT, HOST, () => {
  console.log(`Server listening on http://${HOST}:${PORT}`);
});
