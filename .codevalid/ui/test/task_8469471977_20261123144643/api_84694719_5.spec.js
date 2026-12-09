import { test, expect } from '../../helpers/codevalid-test.js';

test('Visitor without a session is not treated as authenticated', async ({ page }) => {
  // Given: a fresh browser with no session

  // When: the visitor navigates to /todos
  await page.goto('/todos');

  // Then: the visitor is redirected away from /todos and sees no todo list or add-todo form
  await expect(page).not.toHaveURL(/\/todos/);
  await expect(page.getByRole('link', { name: 'Login with GitHub' })).toBeVisible();
  await expect(page.getByPlaceholder('Make a Nuxt demo')).toHaveCount(0);
  await expect(page.getByRole('list')).toHaveCount(0);
  console.log('CODEVALID_TEST_ASSERTION_OK:api_84694719_5');
});
