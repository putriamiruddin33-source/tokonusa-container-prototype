const http = require('http');
const fs = require('fs');
const { Pool } = require('pg');
const { createClient } = require('redis');

const secret = (file, fallback) => {
  try { return fs.readFileSync(file, 'utf8').trim(); } catch { return fallback; }
};

const pool = new Pool({
  host: process.env.DB_HOST,
  database: process.env.DB_NAME,
  user: process.env.DB_USER,
  password: secret(process.env.DB_PASSWORD_FILE, process.env.DB_PASSWORD),
});

const redis = createClient({
  url: `redis://:${process.env.REDIS_PASSWORD}@${process.env.REDIS_HOST}:6379`,
});
redis.connect().catch(console.error);

http.createServer(async (req, res) => {
  try {
    if (req.url === '/health') {
      await pool.query('SELECT 1');
      res.writeHead(200);
      return res.end('ok');
    }
    if (req.method === 'POST' && req.url === '/orders') {
      const r = await pool.query("INSERT INTO orders(item) VALUES ('kopi-toraja') RETURNING id");
      await redis.lPush('notifications', JSON.stringify({ orderId: r.rows[0].id }));
      res.writeHead(201, { 'Content-Type': 'application/json' });
      return res.end(JSON.stringify(r.rows[0]));
    }
    res.writeHead(200);
    res.end('TokoNusa prototype');
  } catch (err) {
    console.error(err);
    res.writeHead(503);
    res.end('unavailable');
  }
}).listen(3000, () => console.log('web listening on :3000'));
