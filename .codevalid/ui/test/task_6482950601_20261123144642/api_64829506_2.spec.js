import { test, expect, signIn } from '../../helpers/codevalid-test.js';

test('User updates their own todo', async ({ page }) => {
  // Given: a signed-in user with one of their own todos (created through the API)
  const uid = 641000000 + Math.floor(Math.random() * 1000000);
  await signIn(page, { id: uid, login: `cv-user-${uid}` });
  const title = `Toggle me ${uid}`;
  const created = await page.request.post('/api/todos', { data: { title } });
  expect(created.ok()).toBeTruthy();
  await page.goto('/todos');
  const row = page.getByRole('listitem').filter({ hasText: title });
  await expect(row).toBeVisible();
  await expect(row.getByText(title)).not.toHaveClass(/line-through/);

  // When: the user flips the switch on the todo
  await row.getByRole('switch').click();

  // Then: the title shows line-through styling
  await expect(row.getByText(title)).toHaveClass(/line-through/);

  // And: it stays completed after reloading
  await page.reload();
  const reloaded = page.getByRole('listitem').filter({ hasText: title });
  await expect(reloaded.getByText(title)).toHaveClass(/line-through/);
  await expect(reloaded.getByRole('switch')).toBeChecked();
  console.log('CODEVALID_TEST_ASSERTION_OK:api_64829506_2');
});
