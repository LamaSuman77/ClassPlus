import http from 'node:http';
import { env } from './config/env';
import { createApp } from './app';
import { logger } from './lib/logger';
import { db } from './lib/firebase';
import { attachRealtime } from './realtime/socket';

const app = createApp();
const server = http.createServer(app);
const realtime = attachRealtime(server);

// Listen on all interfaces so phones on the same Wi-Fi can reach the dev server.
server.listen(env.PORT, '0.0.0.0', () => {
  logger.info(`ClassPluse server listening on http://localhost:${env.PORT} (REST + Socket.io)`);
});

async function shutdown(signal: string) {
  logger.info(`${signal} received, shutting down`);
  await realtime.close();
  server.close();
  await db.terminate();
  process.exit(0);
}
process.on('SIGINT', () => void shutdown('SIGINT'));
process.on('SIGTERM', () => void shutdown('SIGTERM'));

// Last-resort safety net: log a stray rejected promise instead of letting Node exit mid-lecture.
process.on('unhandledRejection', (err) => {
  logger.error({ err }, 'unhandled promise rejection');
});
