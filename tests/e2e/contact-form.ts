import type { Page } from '@playwright/test';

export async function submitSampleContactForm(page: Page) {
	await page.goto('/');
	await sendSampleMessage(page);
}

/** Fills in and sends the form on the page that is already open. */
export async function sendSampleMessage(page: Page) {
	const form = page.locator('#kontakt');
	await form.getByLabel('Navn').fill('Test Person');
	await form.getByLabel('Telefon').fill('12 34 56 78');
	await form.getByLabel('Email').fill('test@example.dk');
	await form.getByLabel('Besked').fill('Jeg vil gerne høre mere om stresscoaching.');
	await form.getByRole('button', { name: /send besked/i }).click();
}
