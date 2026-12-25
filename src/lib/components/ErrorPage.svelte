<script lang="ts">
	import { site } from '#lib/content.js';

	interface Props {
		status: number;
	}
	let { status }: Props = $props();

	const missing = $derived(status === 404);
	const title = $derived(missing ? 'Siden blev ikke fundet' : 'Noget gik galt');
</script>

<svelte:head>
	<title>{title} — {site.name}</title>
</svelte:head>

<main class="grid min-h-screen place-items-center bg-canvas px-6 text-center">
	<div class="max-w-md">
		<p class="font-serif text-6xl text-sage-500">{status}</p>
		<h1 class="mt-4 text-2xl text-forest-900">{title}</h1>
		<p class="mt-3 text-muted">
			{#if missing}
				Den side, du leder efter, findes ikke længere.
			{:else}
				Der opstod en uventet fejl. Prøv igen senere.
			{/if}
		</p>
		<a
			href="/"
			class="mt-8 inline-flex items-center gap-2 rounded-full bg-forest-700 px-7 py-3.5 font-medium text-canvas transition-colors hover:bg-forest-900"
		>
			Tilbage til forsiden
		</a>
	</div>
</main>
