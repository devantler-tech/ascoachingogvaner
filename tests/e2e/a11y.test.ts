import AxeBuilder from '@axe-core/playwright';
import { test, expect } from '@playwright/test';
import { sendSampleMessage, submitSampleContactForm } from './contact-form';

// Accessibility is a tested invariant for this public client-facing site (see AGENTS.md).
// Run axe at WCAG 2.1 A/AA and fail on critical/serious findings only — minor/moderate
// noise (e.g. generated form-element contrast hints) is intentionally not gated.
async function checkA11y(page: import('@playwright/test').Page) {
	const results = await new AxeBuilder({ page })
		.withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'])
		.analyze();
	const blocking = results.violations.filter((v) =>
		['critical', 'serious'].includes(v.impact as string)
	);
	expect(blocking, `a11y violations:\n${JSON.stringify(blocking, null, 2)}`).toEqual([]);
}

// The site is a single prerendered page; `/` carries the hero plus every section
// (services, om-mig, kontakt), so one scan covers the whole public surface.
test('home page has no critical/serious WCAG 2.1 AA violations', async ({ page }) => {
	await page.goto('/');
	await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
	await checkA11y(page);
});

// The contact form's submitted-confirmation state is rendered client-side after the
// section is already in the DOM — re-scan once it is shown so the success message and
// the form's post-submit markup stay accessible too.
test('contact-form confirmation state has no critical/serious WCAG 2.1 AA violations', async ({
	page
}) => {
	await submitSampleContactForm(page);
	await expect(page.getByText(/din mailapp åbner/i)).toBeVisible();
	await checkA11y(page);
});

test('the contact form announces what happens after sending', async ({ page }) => {
	await page.goto('/');
	// The region must be there before the message: screen readers announce text
	// that is added to a status region, not a region that arrives with its text.
	const status = page.locator('#kontakt').getByRole('status');
	await expect(status).toBeAttached();
	await expect(status).toBeEmpty();
	const region = await status.elementHandle();
	await sendSampleMessage(page);
	await expect(status).toContainText(/din mailapp åbner/i);
	// The same region as before, not a new one that arrived with its text.
	expect(await status.evaluate((now, before) => now === before, region)).toBe(true);
});

// axe checks neither the borders of form fields nor their example text.
test('form fields have visible borders and readable example text', async ({ page }) => {
	await page.goto('/');
	const fields = page.locator('#kontakt').locator('input, textarea');
	await expect(fields).toHaveCount(4);
	const contrasts = await fields.evaluateAll((elements) => {
		const canvas = document.createElement('canvas');
		const context = canvas.getContext('2d', { willReadFrequently: true });
		if (!context) throw new Error('a 2d canvas is needed to read colours');
		// Painting the colours resolves any notation and any transparency. The fields
		// are on a white card.
		const luminance = (...layers: string[]) => {
			for (const layer of ['#fff', ...layers]) {
				context.fillStyle = layer;
				context.fillRect(0, 0, 1, 1);
			}
			const [r, g, b] = [...context.getImageData(0, 0, 1, 1).data].map((value) => {
				const channel = value / 255;
				return channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
			});
			return 0.2126 * r + 0.7152 * g + 0.0722 * b;
		};
		const contrast = (color: string, background: string) => {
			const [light, dark] = [luminance(background), luminance(background, color)].sort(
				(a, b) => b - a
			);
			return (light + 0.05) / (dark + 0.05);
		};
		return elements.map((element) => {
			const field = getComputedStyle(element);
			const example = getComputedStyle(element, '::placeholder');
			let opacity = Number(example.opacity);
			for (let part: Element | null = element; part; part = part.parentElement) {
				opacity *= Number(getComputedStyle(part).opacity);
			}
			return {
				name: element.getAttribute('name'),
				opacity,
				border: contrast(field.borderTopColor, field.backgroundColor),
				example: contrast(example.color, field.backgroundColor)
			};
		});
	});
	for (const { name, opacity, border, example } of contrasts) {
		expect.soft(opacity, `opacity of ${name}`).toBe(1);
		expect.soft(border, `border of ${name}`).toBeGreaterThanOrEqual(3);
		expect.soft(example, `example text of ${name}`).toBeGreaterThanOrEqual(4.5);
	}
});

// 320 px is also a 1280 px screen at 400% zoom.
for (const width of [320, 359, 360]) {
	test(`the page does not scroll sideways or split a service title at ${width} px`, async ({ page }) => {
		await page.setViewportSize({ width, height: 640 });
		await page.goto('/');
		await page.evaluate(() => document.fonts.ready);
		expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width);
		const titles = await page.locator('#services article h3').evaluateAll((headings) =>
			headings.map((heading) => {
				const text = document.createRange();
				text.selectNodeContents(heading);
				return {
					lines: text.getClientRects().length,
					overflow: heading.scrollWidth - heading.clientWidth
				};
			})
		);
		expect(titles).toEqual(Array(4).fill({ lines: 1, overflow: 0 }));
	});
}

// Production answers an unknown address with build/404.html (docker/nginx.conf). The preview
// server renders its own error page instead, so these tests serve the file the way nginx does.
async function openUnknownAddress(page: import('@playwright/test').Page) {
	await page.route('**/findes/ikke', (route) =>
		route.fulfill({ status: 404, contentType: 'text/html', path: 'build/404.html' })
	);
	await page.goto('/findes/ikke');
}

test('the page for an unknown address has its own title, main area and styling', async ({ page }) => {
	await openUnknownAddress(page);
	await expect(page.getByRole('main').getByRole('heading', { level: 1 })).toHaveText(
		'Siden blev ikke fundet'
	);
	await expect(page).toHaveTitle(/^Siden blev ikke fundet/);
	// The stylesheet must also load from an address below a folder.
	await expect(page.locator('body')).toHaveCSS('font-family', /Inter Variable/);
});

test('the number on the unknown-address page is readable', async ({ page }) => {
	await openUnknownAddress(page);
	await expect(page.getByText('404', { exact: true })).toBeVisible();
	await checkA11y(page);
});

test.describe('without JavaScript', () => {
	test.use({ javaScriptEnabled: false });

	test('the page for an unknown address still shows its message', async ({ page }) => {
		await openUnknownAddress(page);
		await expect(page.getByRole('heading', { name: 'Siden blev ikke fundet' })).toBeVisible();
		await expect(page.getByRole('link', { name: 'Tilbage til forsiden' })).toHaveAttribute(
			'href',
			'/'
		);
		await expect(page).toHaveTitle(/^Siden blev ikke fundet/);
	});
});
