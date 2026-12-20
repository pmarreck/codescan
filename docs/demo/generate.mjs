import {readFileSync, writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'

// @big_o {"function":"generate::escape","id":"demo_html","n":"input bytes","work":"escaped characters","model":"O(n)"}
const escape = text => text.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
// @big_o {"function":"generate::read","id":"demo_read","n":"file bytes","work":"bytes read","model":"O(n)"}
const read = file => readFileSync(new URL(file, import.meta.url), 'utf8')
const markdown = read('../../README.md')
// @big_o {"function":"generate::section","id":"demo_md","n":"README bytes","work":"delimiter scan","model":"O(n)"}
function section(name) {
	const start = '<!-- demo:' + name + ' -->'
	const end = '<!-- /demo:' + name + ' -->'
	const parts = markdown.split(start)
	assert.equal(parts.length, 2, start)
	const pair = parts[1].split(end)
	assert.equal(pair.length, 2, end)
	return pair[0].trim()
}
// @big_o {"function":"generate::block","id":"demo_code","n":"section bytes","work":"delimiter scan","model":"O(n)"}
function block(name, language) {
	const parts = section(name).split('```' + language + '\n')
	assert.equal(parts.length, 2)
	assert(parts[1].endsWith('\n```'))
	return parts[1].slice(0,-4)
}
const recording = JSON.parse(read('rankings.json'))
const {revision,model,queries} = recording
assert.equal(recording.schema, 1)
const files = new Map()
for (const file of ['access.py','orders.py','shipping.py']) {
	files.set(file, read('example/' + file).trimEnd().split('\n'))
}
const repo = 'https://github.com/pmarreck/codescan'
const site = 'https://pmarreck.github.io/codescan/'
const lead = section('lead')
const demo = block('example','console')
assert(demo.includes('"' + queries[0].query + '" --mode vector --top 1'))
assert(demo.includes('score ' + queries[0].vector[0][4].toFixed(3)))
const modes = [['vector','Semantic'],['lexical','Keyword']]
// @big_o {"function":"generate::source","id":"demo_row","n":"snippet bytes","work":"source bytes emitted","model":"O(n)"}
function source([symbol,file,first,last]) {
	const lines = files.get(file)
	assert(lines && first > 0 && last <= lines.length && first <= last)
	const code = lines.slice(first-1,last).join('\n')
	assert(code.startsWith('def ' + symbol + '('))
	const link = repo + '/blob/yolo/docs/demo/example/' + file + '#L' + first + '-L' + last
	return {symbol,file,first,last,code,link,location:file + ':' + first + '–' + last}
}
const samples = new Map()
function hit(row) {
	const sample = source(row)
	samples.set(sample.symbol, sample)
	return {sample,score:row[4].toFixed(3) + ' · ' + row[5]}
}
const topics = queries.map(({id,label,query,vector,lexical}) =>
	({id,label,query,vector:vector.map(hit),lexical:lexical.map(hit)}))
assert.equal(samples.size, 7)
const corpus = [...samples.values()]
assert.equal(corpus.length, [...files.values()].flat().filter(line => line.startsWith('def ')).length)
function result({sample:{symbol,file,first,last,code,link},score}, index) {
	return `<li data-symbol="${symbol}">
		<div class="location"><span class="rank">0${index+1}</span>
			<a href="${link}">${file}:${first}–${last}</a>
			<span class="score">${score}</span></div>
		<pre data-file="${file}" data-start="${first}" data-end="${last}"><code>${escape(code)}</code></pre>
	</li>`
}
// @big_o {"function":"generate::scenario","id":"demo_scenario","n":"recorded source and query bytes","work":"HTML bytes emitted","model":"O(n)"}
function scenario(item, mode) {
	const links = modes.map(([key,label]) =>
		`<a href="#${item.id}-${key}"${key===mode?' aria-current="true"':''}>${label}</a>`).join('')
	const answers = item[mode]
	const hits = answers.length ? '<ol>' + answers.map(result).join('') + '</ol>' :
		'<p class="empty">No keyword matches. Try Semantic to see where sign-in attempts are checked.</p>'
	return `<article id="${item.id}-${mode}" aria-label="${item.label}, ${mode}">
		<h3>${escape(item.query)} · ${mode}</h3>
		<div class="bar"><nav aria-label="Search mode">${links}</nav>
			<span>${answers.length} ${answers.length===1?'match':'matches'} · top 3</span></div>
		${hits}
		<details><summary>Run this search with Codescan</summary>
			<pre>codescan search "${escape(item.query)}" --mode ${mode} --top 3</pre></details>
	</article>`
}
const data = {
	TITLE: 'Codescan · Search by behavior',
	DESCRIPTION: escape(lead.split('. ')[0] + '.'),
	SITE: site, REPO: repo, LEAD: escape(lead), EXAMPLE: escape(demo),
	START: escape(block('start','bash')), MODEL: escape(model), REV: revision.slice(0,8),
	META: JSON.stringify({schema:1,kind:'guide',title:'Codescan',demo:'live-fields-and-recordings',revision,model}).replaceAll('<','\\u003c'),
	DATA: JSON.stringify({topics,corpus}).replaceAll('<','\\u003c'),
	ELM: readFileSync(process.argv[3], 'utf8').replace(/<\/script/gi,'<\\/script'),
	WASM: readFileSync(process.argv[4]).toString('base64'),
	QUESTIONS: queries.map(({id,query}) =>
		`<a href="#${id}-vector" data-topic="${id}">${escape(query)}?<span aria-hidden="true">↗</span></a>`).join('\n'),
	RESULTS: topics.flatMap(item => modes.map(([key]) => scenario(item,key))).join('\n'),
	CONTROL: read('ports.js'), STYLE: read('demo.css'),
	ICON: 'data:image/svg+xml,' + encodeURIComponent(read('mark.svg')).replaceAll("'",'%27')
}
const html = read('page.html').replace(/@@([A-Z]+)@@/g, (_,key) => {
	assert(Object.hasOwn(data,key), key)
	return data[key]
})
for (const name of ['index.html','README.html']) writeFileSync(process.argv[2] + '/' + name, html)
