// Platform boundary only. Elm owns validation, selection, ranking and display.
if (window.Elm?.Main) {
	const app = Elm.Main.init({
		node: document.getElementById('workbench'),
		flags: {hash: location.hash, samples: document.getElementById('samples').textContent}
	})
	const changed = () => app.ports.route.send(location.hash)
	addEventListener('hashchange', changed)
	app.ports.title.subscribe(value => { document.title = value })
	app.ports.resetRoute.subscribe(() => { location.hash = 'delivery-vector' })

	let engine
	const encoder = new TextEncoder()
	// @big_o {"function":"ports::run","id":"field_bridge","n":"seven bounded symbols","work":"guest calls","model":"O(n)"}
	function run({id, query, corpus}) {
		let scores = null
		try {
			if (!engine) {
				const bytes = Uint8Array.from(atob(document.getElementById('matcher').textContent), c => c.charCodeAt(0))
				engine = new WebAssembly.Instance(new WebAssembly.Module(bytes)).exports
			}
			scores = corpus.map(({symbol, code}) => {
				const split = code.indexOf('\n')
				const fields = [query, symbol, code.slice(0, split), code.slice(split + 1)]
				const memory = new Uint8Array(engine.memory.buffer, engine.input(), engine.capacity())
				let offset = 0
				const lengths = fields.map(field => {
					const bytes = encoder.encode(field)
					memory.set(bytes, offset)
					offset += bytes.length
					return bytes.length
				})
				return engine.score(...lengths)
			})
		} catch {
			engine = undefined
		}
		app.ports.response.send({id, scores})
	}
	app.ports.request.subscribe(run)
	addEventListener('pagehide', event => {
		if (!event.persisted) {
			removeEventListener('hashchange', changed)
			app.ports.request.unsubscribe(run)
			engine = undefined
		}
	})
}
