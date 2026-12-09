import { test, expect, signIn } from '../../helpers/codevalid-test.js';

test('Change appears in the list before the server confirms it', async ({ page }) => {
  test.setTimeout(60000);
  // Given: a signed-in user on the optimistic todos page
  const uid = 643000000 + Math.floor(Math.random() * 1000000);
  await signIn(page, { id: uid, login: `cv-user-${uid}` });
  const title = `Optimistic ${uid}`;
  await page.goto('/optimistic-todos');
  await expect(page.getByPlaceholder('Make a Nuxt demo')).toBeVisible();

  // And: the network is throttled (3 s latency on every request)
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Network.enable');
  await cdp.send('Network.emulateNetworkConditions', {
    offline: false, latency: 3000, downloadThroughput: -1, uploadThroughput: -1,
  });
  let postFinished = false;
  page.on('requestfinished', (req) => {
    if (req.method() === 'POST' && new URL(req.url()).pathname === '/api/todos') postFinished = true;
  });

  // When: the user adds a todo
  await page.getByPlaceholder('Make a Nuxt demo').fill(title);
  await page.locator('form button[type="submit"]').click();

  // Then: the new todo is in the list immediately, before the request has finished
  await expect(page.getByRole('listitem').filter({ hasText: title })).toBeVisible({ timeout: 1500 });
  expect(postFinished).toBe(false);
  console.log('CODEVALID_TEST_ASSERTION_OK:api_64829506_4');
});
