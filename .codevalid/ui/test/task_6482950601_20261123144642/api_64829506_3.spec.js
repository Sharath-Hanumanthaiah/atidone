import { test, expect, signIn } from '../../helpers/codevalid-test.js';

test('User deletes their own todo', async ({ page }) => {
  // Given: a signed-in user with one of their own todos (created through the API)
  const uid = 642000000 + Math.floor(Math.random() * 1000000);
  await signIn(page, { id: uid, login: `cv-user-${uid}` });
  const title = `Delete me ${uid}`;
  const created = await page.request.post('/api/todos', { data: { title } });
  expect(created.ok()).toBeTruthy();
  await page.goto('/todos');
  const row = page.getByRole('listitem').filter({ hasText: title });
  await expect(row).toBeVisible();

  // When: the user clicks the red x button on the todo
  await row.getByRole('button').click();

  // Then: a toast says the todo was deleted and it is gone from the list
  await expect(page.getByText(`Todo "${title}" deleted.`)).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: title })).toHaveCount(0);

  // And: it is still gone after reloading
  await page.reload();
  await expect(page.getByPlaceholder('Make a Nuxt demo')).toBeVisible();
  await expect(page.getByRole('listitem').filter({ hasText: title })).toHaveCount(0);
  console.log('CODEVALID_TEST_ASSERTION_OK:api_64829506_3');
});
