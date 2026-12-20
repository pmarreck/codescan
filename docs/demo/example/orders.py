def can_return(order, today):
	return not order.final_sale and (today - order.delivered).days <= 30


def refund_total(order):
	return order.subtotal - order.discount


def dispatch(order):
	return order.paid and all(item.available for item in order.items)
