
A Clarity smart contract for coordinating shipment jobs between farmers and transporters with transparent pricing and a simple token-governed parameter system. The contract keeps everything on-chain: registrations, shipment listings, bids, winner selection, escrowed funds, and completion.

Key points:
- No cross-contract calls or traits. A minimal internal fungible token powers payments and voting.
- Farmers post shipments with a reserve price; transporters submit bids.
- Farmers select a winning bid; funds are escrowed and released on completion.
- A DAO token controls parameters like protocol fee and quorum.

## Components

- Internal token: balances, transfer, mint (owner only), and total supply.
- Registries: farmers and transporters (per principal, on-chain opt-in).
- Shipments: on-chain records with status and escrow logic.
- Bids: each shipment accepts multiple bids; prices are transparent.
- Matching: farmer selects a winning bid.
- Escrow: escrowed token amount is released when shipment completes; protocol fee goes to treasury.
- Governance: token-weighted proposals to adjust protocol parameters.

## Data model

- Farmers/Transporters: simple flags in maps keyed by principal.
- Shipments: map keyed by shipment-id (uint). Stores owner (farmer), metadata, reserve-price, status, escrow amount, and selected bid.
- Bids: nested map keyed by (shipment-id, bidder) with amount and timestamp.
- Token: maps for balances and variables for total-supply and token metadata.
- Governance: proposals stored by id with votes and deadlines; execution updates parameters.

## Workflow

1. Registration: call `register-farmer` or `register-transporter`.
2. Token: contract owner mints tokens to users for testing or distribution.
3. Post shipment: farmer calls `create-shipment` with details and reserve price.
4. Bid: transporter calls `place-bid` with an amount.
5. Select: farmer calls `select-winner` to choose a bid; escrow is set aside.
6. Complete: farmer calls `complete-shipment`; transporter receives payment minus protocol fee, treasury receives the fee.
7. Governance: any token holder can propose param changes; votes are weighted by balances at vote time. If quorum reached before deadline, proposal can be executed.

## Parameters

- `protocol-fee-bps`: fee in basis points charged on payout.
- `min-quorum-bps`: quorum needed to pass a proposal.
- `proposal-duration`: number of blocks a proposal stays open.
- `treasury`: address to receive fees.

## Development

- Project bootstrapped with Clarinet.
- Single contract at `contracts/agro-dao.clar`.
- No external dependencies.

## Commands

- Check contracts:
  - `clarinet check`
- Run tests (if/when added):
  - `clarinet test`

## Security considerations

- Escrow balances are maintained on-chain within the same token ledger to avoid cross-contract calls.
- Only the shipment owner can select a winner or complete their shipment.
- Governance execution restricted to proposals that meet quorum and are not expired.

## License

MIT