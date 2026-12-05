import { KeyedThrottle } from '../src/realtime/throttle';
import { sleep } from './socket-helpers';

describe('KeyedThrottle', () => {
  it('a broadcast that throws is logged, not an unhandled rejection that would stop the server', async () => {
    const unhandled: unknown[] = [];
    const onUnhandled = (err: unknown) => unhandled.push(err);
    process.on('unhandledRejection', onUnhandled);
    try {
      const throttle = new KeyedThrottle(20);
      throttle.run('results:s1', async () => {
        throw new Error('Firestore unavailable');
      });
      await sleep(50);
      expect(unhandled).toEqual([]);

      // The throttle keeps working afterwards: the next update still goes out.
      let ran = 0;
      throttle.run('results:s1', () => {
        ran += 1;
      });
      await sleep(50);
      expect(ran).toBe(1);
      throttle.clear();
    } finally {
      process.off('unhandledRejection', onUnhandled);
    }
  });
});
