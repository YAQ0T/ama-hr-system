require('dotenv').config();
const fs = require('fs');
const path = require('path');
const bcrypt = require('bcryptjs');
const { Pool } = require('pg');

const pool = new Pool({ connectionString: process.env.DATABASE_URL });

async function run() {
  const schemaSql = fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8');
  await pool.query(schemaSql);
  const users = [
    { id: 'u1', username: 'admin', name: 'Ameen (Admin)', role: 'admin', password: 'admin123', team: 'hq', targetHours: 8 },
    { id: 'u2', username: 'manager_ops', name: 'Yousef (Manager)', role: 'manager', password: 'managerops123', team: 'ops', targetHours: 8 },
    { id: 'u3', username: 'manager_tech', name: 'Yaqot (Manager)', role: 'manager', password: 'managertech123', team: 'tech', targetHours: 8 },
    { id: 'u4', username: 'amer', name: 'Amer (Worker)', role: 'worker', password: 'worker123', team: 'ops', targetHours: 8 },
    { id: 'u5', username: 'hisham', name: 'Hisham (Worker)', role: 'worker', password: 'worker123', team: 'ops', targetHours: 8 },
    { id: 'u6', username: 'rajae', name: 'Rajae (Worker)', role: 'worker', password: 'worker123', team: 'ops', targetHours: 8 },
    { id: 'u7', username: 'sana', name: 'Sana (Accounter)', role: 'worker', password: 'worker123', team: 'acc', targetHours: 8 },
  ];

  for (const u of users) {
    const pinHash = await bcrypt.hash(u.password, 10);
    await pool.query(
      `insert into users (id, username, name, role, team, pin_hash, target_hours)
       values ($1,$2,$3,$4,$5,$6,$7)
       on conflict (id) do update set username = excluded.username, name = excluded.name, role = excluded.role, team = excluded.team, pin_hash = excluded.pin_hash, target_hours = excluded.target_hours`,
      [u.id, u.username, u.name, u.role, u.team || null, pinHash, u.targetHours ?? null],
    );
  }

  const shiftRules = [
    { team: 'ops', start_hour: 9, end_hour: 17 },
    { team: 'tech', start_hour: 10, end_hour: 18 },
  ];
  for (const r of shiftRules) {
    await pool.query(
      `insert into shift_rules (team, start_hour, end_hour)
       values ($1,$2,$3)
       on conflict do nothing`,
      [r.team, r.start_hour, r.end_hour],
    );
  }

  const holidays = [
    { day: '2025-01-01', label: 'New Year' },
    { day: '2025-05-01', label: 'Labor Day' },
  ];
  for (const h of holidays) {
    await pool.query(
      `insert into holidays (day, label)
       values ($1,$2)
       on conflict (day) do update set label = excluded.label`,
      [h.day, h.label],
    );
  }

  console.log('Seed complete.');
  await pool.end();
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
