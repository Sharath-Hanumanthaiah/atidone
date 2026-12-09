import { test, expect, useMock } from '../../helpers/codevalid-test.js';

test('Cancelled or failed GitHub authentication creates no session', async ({ page }) => {
  test.setTimeout(60000);
  // Given: a signed-out visitor; the visitor will deny access on the GitHub authorization page
  await page.goto('/');
  const login = page.getByRole('link', { name: 'Login with GitHub' });
  await expect(login).toBeVisible();

  // When: the visitor starts sign in with GitHub, denies access, and returns to /todos
  // (chosen right before the click: the provider's page navigation carries no mock session)
  await useMock('GET /__cv/oauth/github/authorize', 'denied');
  await login.click();
  await expect(page).toHaveURL(/\/api\/auth\/github\?.*error=access_denied/);
  await page.goto('/todos');

  // Then: the visitor is not signed in and is redirected away from /todos
  await expect(page).not.toHaveURL(/\/todos/);
  await expect(page.getByRole('link', { name: 'Login with GitHub' })).toBeVisible();
  await expect(page.getByPlaceholder('Make a Nuxt demo')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Todos', exact: true })).toHaveCount(0);
  console.log('CODEVALID_TEST_ASSERTION_OK:api_84694719_3');
});
