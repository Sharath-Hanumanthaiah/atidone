import { test, expect, signIn } from '../../helpers/codevalid-test.js';

test('Signed-in user stays signed in on a later visit', async ({ page }) => {
  // Given: a user who already signed in with GitHub (own user id so the list holds this test's todos)
  const uid = 846900000 + Math.floor(Math.random() * 1000000);
  const login = `cv-user-${uid}`;
  await signIn(page, { id: uid, login });
  const title = `Later visit todo ${uid}`;
  const created = await page.request.post('/api/todos', { data: { title, completed: 0 } });
  expect(created.status()).toBe(200);

  // When: the user leaves the app and later comes back to /todos with the existing session
  await page.goto('about:blank');
  await page.goto('/todos');

  // Then: /todos loads with the user's todos and no GitHub sign-in prompt
  await expect(page).toHaveURL(/\/todos$/);
  await expect(page.getByRole('button', { name: login })).toBeVisible();
  await expect(page.getByPlaceholder('Make a Nuxt demo')).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: title })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Login with GitHub' })).toHaveCount(0);
  console.log('CODEVALID_TEST_ASSERTION_OK:api_84694719_2');
});
