import { test, expect, signIn } from '../../helpers/codevalid-test.js';

test('List refreshes in the background after a change', async ({ page }) => {
  test.setTimeout(60000);
  // Given: a signed-in user with one todo, the page open in two tabs (same session)
  const uid = 644000000 + Math.floor(Math.random() * 1000000);
  await signIn(page, { id: uid, login: `cv-user-${uid}` });
  const existing = `Existing ${uid}`;
  const fromB = `Added in tab B ${uid}`;
  const created = await page.request.post('/api/todos', { data: { title: existing } });
  expect(created.ok()).toBeTruthy();

  await page.goto('/optimistic-todos');
  const rowA = page.getByRole('listitem').filter({ hasText: existing });
  await expect(rowA).toBeVisible();

  const tabB = await page.context().newPage();
  await tabB.goto('/optimistic-todos');
  await expect(tabB.getByRole('listitem').filter({ hasText: existing })).toBeVisible();

  // When: a todo is added in tab B and confirmed by the server
  await tabB.getByPlaceholder('Make a Nuxt demo').fill(fromB);
  await tabB.locator('form button[type="submit"]').click();
  await expect(tabB.getByRole('listitem').filter({ hasText: fromB }).getByRole('switch')).toBeEnabled();

  // Tab A has not refetched yet
  await expect(page.getByRole('listitem').filter({ hasText: fromB })).toHaveCount(0);

  // And: a todo is toggled in tab A
  await rowA.getByRole('switch').click();

  // Then: after its background refresh, tab A also shows the todo added in tab B
  await expect(page.getByRole('listitem').filter({ hasText: fromB })).toBeVisible();
  await expect(rowA.getByText(existing)).toHaveClass(/line-through/);
  console.log('CODEVALID_TEST_ASSERTION_OK:api_64829506_5');
});
