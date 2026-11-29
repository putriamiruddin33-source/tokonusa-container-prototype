const { createClient } = require('redis');

const redis = createClient({
  url: `redis://:${process.env.REDIS_PASSWORD}@${process.env.REDIS_HOST}:6379`,
});

(async () => {
  await redis.connect();
  console.log('notification worker ready');
  for (;;) {
    const msg = await redis.brPop('notifications', 0);
    console.log('kirim notifikasi untuk', msg.element);
  }
})().catch((e) => { console.error(e); process.exit(1); });
