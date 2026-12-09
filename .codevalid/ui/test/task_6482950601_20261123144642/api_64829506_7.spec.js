import { test, expect, signIn } from '../../helpers/codevalid-test.js';

test('Interface stays usable while a change is saving', async ({ page }) => {
  test.setTimeout(60000);
  // Given: a signed-in user on the optimistic todos page
  const uid = 645000000 + Math.floor(Math.random() * 1000000);
  await signIn(page, { id: uid, login: `cv-user-${uid}` });
  const first = `First quick ${uid}`;
  const second = `Second quick ${uid}`;
  await page.goto('/optimistic-todos');
  const input = page.getByPlaceholder('Make a Nuxt demo');
  await expect(input).toBeVisible();

  // When: the user adds a todo and immediately adds another, without waiting for the save
  await input.fill(first);
  await input.press('Enter');
  await expect(input).toBeEnabled();
  await expect(input).toHaveValue('');
  await input.fill(second);
  await input.press('Enter');

  // Then: both changes appear right away
  await expect(page.getByRole('listitem').filter({ hasText: first })).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: second })).toBeVisible();

  // And: once saved and refreshed (server ids, so the switch is enabled), both remain in the list
  await expect(page.getByRole('listitem').filter({ hasText: first }).getByRole('switch')).toBeEnabled();
  await expect(page.getByRole('listitem').filter({ hasText: second }).getByRole('switch')).toBeEnabled();
  await page.reload();
  await expect(page.getByRole('listitem').filter({ hasText: first })).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: second })).toBeVisible();
  console.log('CODEVALID_TEST_ASSERTION_OK:api_64829506_7');
});
