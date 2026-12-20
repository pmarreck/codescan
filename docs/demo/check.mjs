import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const root = process.argv[2]
const html = readFileSync(root + '/README.html', 'utf8')
assert.match(html, /how much does delivery cost/, 'Show the question before JavaScript runs')
assert.match(html, /shipping\.py:1[–-]4/, 'Show the real source range before JavaScript runs')
assert.match(html, /subtotal &gt;= 5000/, 'Show the condition, not just the symbol')
assert.match(html, /0\.511/)
assert.match(html, /precomputed|recorded/i)
assert(!/@@[A-Z]+@@|\/home\/|\/nix\/store|localhost|localStorage|sessionStorage|indexedDB|fetch\(/.test(html))
const meta = [...html.matchAll(/<script type="application\/json" id="frontmatter">([^<]+)<\/script>/g)]
assert.equal(meta.length, 1)
assert.equal(JSON.parse(meta[0][1]).schema, 1)
const scenarios = [...html.matchAll(/<article id="([a-z-]+)"[^>]*>([\s\S]*?)<\/article>/g)]
assert.deepEqual(scenarios.map(m => m[1]).sort(), [
	'access-lexical', 'access-vector', 'delivery-lexical', 'delivery-vector',
	'returns-lexical', 'returns-vector'
])
const expected = {
	'delivery-vector': ['postage_cents', 'refund_total', 'can_return'],
	'delivery-lexical': ['delivery_days'],
	'access-vector': ['may_sign_in', 'can_manage_orders', 'can_return'],
	'access-lexical': [],
	'returns-vector': ['can_return', 'delivery_days', 'refund_total'],
	'returns-lexical': ['can_manage_orders', 'can_return', 'dispatch']
}
for (const [,id,body] of scenarios) {
	const rows = [...body.matchAll(/data-symbol="(\w+)"/g)].map(m => m[1])
	assert.deepEqual(rows, expected[id], id)
	const snippets = [...body.matchAll(/data-file="(\w+\.py)" data-start="(\d+)" data-end="(\d+)"><code>([^<]*)<\/code>/g)]
	assert.equal(snippets.length, rows.length)
	for (const [index,[,file,start,end,snippet]] of snippets.entries()) {
		const source = readFileSync(new URL('example/' + file, import.meta.url), 'utf8').split('\n')
		const code = snippet.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&')
		assert(code.startsWith('def ' + rows[index] + '('))
		const href = 'https://github.com/pmarreck/codescan/blob/yolo/docs/demo/example/' + file + '#L' + start + '-L' + end
		assert(body.includes('href="' + href + '">' + file + ':' + start + '–' + end + '</a>'), href)
		assert.equal(source.slice(Number(start)-1, Number(end)).join('\n'), code)
	}
}
for (const [,target] of html.matchAll(/href="#([^"]+)"/g)) assert(html.includes('id="' + target + '"'), target)
assert.equal(readFileSync(root + '/index.html', 'utf8'), html)
assert(html.includes('Elm.Main.init('), 'Mount the Elm search workbench')
const fixtures = JSON.parse(html.match(/id="samples">([^<]+)<\/script>/)[1])
assert.deepEqual(fixtures.corpus.map(s => s.symbol).sort(), [
	'can_manage_orders', 'can_return', 'delivery_days', 'dispatch',
	'may_sign_in', 'postage_cents', 'refund_total'
])
for (const topic of fixtures.topics) {
	for (const mode of ['vector','lexical']) {
		const route = topic.id + '-' + mode
		assert.deepEqual(topic[mode].map(hit => hit.sample.symbol), expected[route])
		for (const {sample} of topic[mode]) {
			assert.deepEqual(sample, fixtures.corpus.find(row => row.symbol === sample.symbol))
		}
	}
}
const wasm = html.match(/id="matcher">([\w+/=]+)<\/script>/)
assert(wasm, 'Embed the real field matcher, including for offline use')
const module = new WebAssembly.Module(Buffer.from(wasm[1], 'base64'))
assert.deepEqual(WebAssembly.Module.imports(module), [])
const engine = new WebAssembly.Instance(module).exports
const memory = new Uint8Array(engine.memory.buffer, engine.input(), engine.capacity())
function score(query) {
	const fields = [query, 'refund_total', 'def refund_total(order):', 'return order.subtotal - order.discount'].map(s => Buffer.from(s))
	memory.set(Buffer.concat(fields))
	return engine.score(...fields.map(bytes => bytes.length))
}
assert.equal(score('refundTotal'), 1)
assert(Math.abs(score('discount') - 0.4) < 0.0001)
assert.equal(score('postage'), 0)
assert.equal(score('  '), -1)
assert.equal(score('a'.repeat(513)), -1)
assert.equal(engine.score(1, 0xffffffff, 0, 0), -1)
assert.equal(score('refund_total'), 1)
console.log('Verified live matcher, six recorded rankings, fallback, links and source ranges.')
