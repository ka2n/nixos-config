// Charge.tla in the words of someone paying at a checkout.
export const title = 'Paying with retries';

export function state({ sent, charges, replies, confirmed }) {
  if (charges >= 2) return 'Card charged twice';
  if (confirmed) return 'Paid, customer sees success';
  if (charges === 1) return replies > 0 ? 'Charged, reply on its way' : 'Charged, customer still waiting';
  if (sent === 0) return 'Ready to pay';
  return sent === 1 ? 'Payment request sent' : 'Retried before any reply';
}

export function step(action, from, to) {
  switch (action) {
    case 'Send': return from.sent === 0 ? 'customer presses Pay' : 'app retries after a timeout';
    case 'Handle': return to.charges > from.charges ? 'server charges the card' : 'server sees the repeat and skips the charge';
    case 'LoseReply': return 'network drops the reply';
    case 'Receive': return 'app shows success';
  }
}
