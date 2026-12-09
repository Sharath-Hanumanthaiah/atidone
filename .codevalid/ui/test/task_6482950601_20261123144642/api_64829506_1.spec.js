import { test, expect, signIn } from '../../helpers/codevalid-test.js';

test('User creates a todo and sees it in their list', async ({ page }) => {
  // Given: a signed-in user (own user id so the embedded DB holds only this test's todos)
  const uid = 640000000 + Math.floor(Math.random() * 1000000);
  await signIn(page, { id: uid, login: `cv-user-${uid}` });
  const title = `Write UI check ${uid}`;
  await page.goto('/todos');

  // When: the user types a title and clicks the plus button
  await page.getByPlaceholder('Make a Nuxt demo').fill(title);
  await page.locator('form button[type="submit"]').click();

  // Then: a toast says the todo was created and it is in the list
  await expect(page.getByText(`Todo "${title}" created.`)).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: title })).toBeVisible();

  // And: it is still there after reloading
  await page.reload();
  await expect(page.getByRole('listitem').filter({ hasText: title })).toBeVisible();
  console.log('CODEVALID_TEST_ASSERTION_OK:api_64829506_1');
});
