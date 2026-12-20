def postage_cents(subtotal):
	if subtotal >= 5000:
		return 0
	return 595


def delivery_days(region):
	return 2 if region == "local" else 5
