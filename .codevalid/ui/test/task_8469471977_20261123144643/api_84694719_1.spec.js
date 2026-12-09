import { test, expect, useMock } from '../../helpers/codevalid-test.js';

test('User signs in with GitHub and returns signed in', async ({ page }) => {
  test.setTimeout(60000);
  // Given: a signed-out visitor on the app; the mock GitHub provider authorizes successfully
  await page.goto('/');
  const login = page.getByRole('link', { name: 'Login with GitHub' });
  await expect(login).toBeVisible();

  // When: the visitor chooses "Login with GitHub" and authenticates at GitHub
  // (chosen right before the click: the provider's page navigation carries no mock session)
  await useMock('GET /__cv/oauth/github/authorize', 'default');
  await login.click();

  // Then: the callback redirects back into the app, signed in as the GitHub user
  await expect(page).toHaveURL(/\/todos$/);
  await expect(page.getByRole('button', { name: 'cv-user' })).toBeVisible();

  // And: a todo created in this session shows in the user's list on /todos
  const title = `GitHub sign-in todo ${Date.now()}-${Math.floor(Math.random() * 100000)}`;
  const created = await page.request.post('/api/todos', { data: { title, completed: 0 } });
  expect(created.status()).toBe(200);
  await page.goto('/todos');
  await expect(page).toHaveURL(/\/todos$/);
  await expect(page.getByPlaceholder('Make a Nuxt demo')).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: title })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Login with GitHub' })).toHaveCount(0);

  // Cleanup: remove the todo this spec created
  const todo = await created.json();
  await page.request.delete(`/api/todos/${todo.id}`);
  console.log('CODEVALID_TEST_ASSERTION_OK:api_84694719_1');
});
