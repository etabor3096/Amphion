import { expect, test } from 'vitest'

test('broken on purpose to show firebase-tests blocks the merge (#43)', () => {
  expect(2 + 2).toBe(5)
})
