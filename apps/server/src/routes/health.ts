import { Router } from 'express';
import { db } from '../lib/firebase';

export const healthRouter = Router();

healthRouter.get('/', async (_req, res) => {
  let firestore: 'up' | 'down' = 'up';
  try {
    await db.collection('_health').doc('ping').get();
  } catch {
    firestore = 'down';
  }
  res.status(firestore === 'up' ? 200 : 503).json({
    status: firestore === 'up' ? 'ok' : 'degraded',
    db: firestore,
    uptime: Math.round(process.uptime()),
    timestamp: new Date().toISOString(),
  });
});
