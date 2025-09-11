# Produce Supply Tracking
Track agricultural produce from farm to market with blockchain-powered supply chain transparency.

## 🎯 Features

- 👨‍🌾 Farmer registration and profile management
- 📦 Batch creation and tracking
- 🚛 Transport history logging
- 🌡️ Environmental monitoring (temperature, humidity)
- ✅ Certification verification
- 🔍 Batch authenticity verification

## 📋 Technical Overview

The smart contract implements:
- Secure ownership controls
- Efficient data mapping structures
- Comprehensive tracking capabilities
- Environmental condition monitoring
- Transport history with up to 50 records per batch

## 🛠️ Usage

### Prerequisites
- Clarinet CLI installed
- Stacks blockchain development environment

### Deploy and Test
1. Initialize project:
```bash
clarinet new produce-supply-tracking && cd produce-supply-tracking
```

2. Deploy contract:
```bash
clarinet deploy
```

3. Run test suite:
```bash
clarinet test
```

### Key Functions

1. **Register Farmer**
```clarity
(contract-call? .produce-supply-tracking register-farmer "Organic Farms" "California, USA")
```

2. **Create Batch**
```clarity
(contract-call? .produce-supply-tracking create-batch "Organic Tomatoes" u1000 i75 i60 "Farm Storage" (list "USDA Organic"))
```

3. **Update Status**
```clarity
(contract-call? .produce-supply-tracking update-batch-status u1 "in-transit" "Distribution Center" i72)
```

## 🔒 Security Features

- Owner-only administrative functions
- Input validation
- Status transition controls
- Immutable tracking history

## 🧪 Testing

Test coverage includes:
- Farmer registration flows
- Batch creation and updates
- Transport record management
- Access control verification
- Edge case handling

## 🔄 Optimization Considerations

- Efficient data structures using maps
- Bounded lists for transport history
- Minimal storage overhead
- Gas-optimized operations
