/** @type {import('jest').Config} */
module.exports = {
  testEnvironment: 'node',
  roots: ['<rootDir>/tests'],
  setupFiles: ['<rootDir>/tests/setup-env.ts'],
  // Transpile only (fast); `npm run typecheck` does the full type check. `jose` (used by
  // firebase-admin) ships only as ES modules, so it is transpiled to CommonJS as well.
  transform: { '^.+\.[tj]s$': ['ts-jest', { tsconfig: { allowJs: true, isolatedModules: true } }] },
  transformIgnorePatterns: ['node_modules/(?!jose/)'],
  testTimeout: 20000,
  maxWorkers: 1, // test files share one emulator
};
