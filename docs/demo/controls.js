// All six destinations and snippets are present in the initial HTML.
// @big_o {"function":"controls::select","id":"demo_select","n":"rendered routes","work":"route visits","model":"O(n)"}
function select() {
	const views = document.querySelectorAll('article')
	const current = [...views].find(view => '#' + view.id === location.hash) || views[0]
	const [topic,mode] = current.id.split('-')
	for (const view of views) {
		view.hidden = view !== current
		view.querySelector('details').open = false
	}
	for (const link of document.querySelectorAll('[data-topic]')) {
		link.href = '#' + link.dataset.topic + '-' + mode
		if (link.dataset.topic === topic) link.setAttribute('aria-current','true')
		else link.removeAttribute('aria-current')
	}
	document.title = 'Codescan · ' + current.getAttribute('aria-label')
	document.querySelector('#announce').textContent = current.getAttribute('aria-label') +
		': ' + current.querySelector('.bar span').textContent
}
select()
addEventListener('hashchange', select)
document.querySelector('#reset').addEventListener('click', () => {
	for (const detail of document.querySelectorAll('details')) detail.open = false
	if (location.hash !== '#delivery-vector') location.hash = 'delivery-vector'
	select()
	document.querySelector('[data-topic]').focus({preventScroll:true})
})
document.querySelector('#reset').hidden = false
