// DEMO DATA ONLY (BULA-103 prototype). Fictional restaurant, staff and
// payments. Payment references are made up and match no real transaction.
// Nothing here may be imported by production code.
import '../domain/models.dart';

const demoRestaurantName = 'Selam Café & Restaurant';
const demoArea = Bilingual('Bole, Addis Ababa', 'ቦሌ፣ አዲስ አበባ');

/// Demo-only PINs, one per account (QA-003: no shared PIN). Shown only in
/// the demo accounts list of a demo build. Production stores no PINs on the
/// device: the hub keeps slow salted hashes (BULA-105).
const demoPins = <String, String>{
  's-abebe': '2580',
  's-hirut': '1470',
  's-dawit': '3690',
  's-meron': '1593',
  's-tigist': '7531',
  's-selam': '8642',
};

const demoStaff = <StaffMember>[
  StaffMember(
    id: 's-abebe',
    name: Bilingual('Abebe Kebede', 'አበበ ከበደ'),
    role: StaffRole.waiter,
    initials: 'AK',
    colorValue: 0xFFC8452D,
  ),
  StaffMember(
    id: 's-hirut',
    name: Bilingual('Hirut Alemu', 'ሂሩት ዓለሙ'),
    role: StaffRole.waiter,
    initials: 'HA',
    colorValue: 0xFF2F7D5B,
  ),
  StaffMember(
    id: 's-dawit',
    name: Bilingual('Dawit Tesfaye', 'ዳዊት ተስፋዬ'),
    role: StaffRole.waiter,
    initials: 'DT',
    colorValue: 0xFF3B6EA8,
  ),
  StaffMember(
    id: 's-meron',
    name: Bilingual('Meron Girma', 'ሜሮን ግርማ'),
    role: StaffRole.cashier,
    initials: 'MG',
    colorValue: 0xFF8E5BB5,
  ),
  StaffMember(
    id: 's-tigist',
    name: Bilingual('Tigist Bekele', 'ትዕግስት በቀለ'),
    role: StaffRole.kitchen,
    initials: 'TB',
    colorValue: 0xFFE0A43A,
  ),
  StaffMember(
    id: 's-selam',
    name: Bilingual('Selamawit Haile', 'ሰላማዊት ኃይሌ'),
    role: StaffRole.owner,
    initials: 'SH',
    colorValue: 0xFF4A2C21,
  ),
];

const demoCategories = <MenuCategory>[
  MenuCategory('breakfast', Bilingual('Breakfast', 'ቁርስ')),
  MenuCategory('mains', Bilingual('Main dishes', 'ዋና ምግቦች')),
  MenuCategory('fasting', Bilingual('Fasting', 'የፆም ምግቦች')),
  MenuCategory('hot', Bilingual('Coffee & tea', 'ቡና እና ሻይ')),
  MenuCategory('cold', Bilingual('Cold drinks', 'ቀዝቃዛ መጠጦች')),
];

int _b(int birr) => birr * 100;

final demoMenu = <MenuItem>[
  MenuItem(
    id: 'm-firfir',
    categoryId: 'breakfast',
    name: const Bilingual('Firfir', 'ፍርፍር'),
    description: const Bilingual(
      'Torn injera tossed in spiced berbere sauce',
      'በበርበሬ ወጥ የተለወሰ እንጀራ',
    ),
    priceSantim: _b(300),
    art: DishArt.firfir,
    spicy: true,
    prepMinutes: 8,
  ),
  MenuItem(
    id: 'm-ful',
    categoryId: 'breakfast',
    name: const Bilingual('Ful', 'ፉል'),
    description: const Bilingual(
      'Fava beans, egg, tomato, green chili, fresh bread',
      'ባቄላ፣ እንቁላል፣ ቲማቲም እና ቃሪያ ከዳቦ ጋር',
    ),
    priceSantim: _b(260),
    art: DishArt.ful,
    popular: true,
    prepMinutes: 7,
  ),
  MenuItem(
    id: 'm-chechebsa',
    categoryId: 'breakfast',
    name: const Bilingual('Chechebsa', 'ጨጨብሳ'),
    description: const Bilingual(
      'Flatbread flakes with niter kibbeh and honey',
      'በንጥር ቅቤና በማር የተዘጋጀ ጨጨብሳ',
    ),
    priceSantim: _b(320),
    art: DishArt.firfir,
    prepMinutes: 9,
  ),
  MenuItem(
    id: 'm-doro',
    categoryId: 'mains',
    name: const Bilingual('Doro Wat', 'ዶሮ ወጥ'),
    description: const Bilingual(
      'Slow-cooked chicken stew, boiled egg, ayib',
      'በዝግታ የበሰለ የዶሮ ወጥ ከእንቁላልና ከአይብ ጋር',
    ),
    priceSantim: _b(950),
    art: DishArt.doroWat,
    spicy: true,
    popular: true,
    prepMinutes: 15,
  ),
  MenuItem(
    id: 'm-kitfo',
    categoryId: 'mains',
    name: const Bilingual('Special Kitfo', 'ልዩ ክትፎ'),
    description: const Bilingual(
      'Minced beef with mitmita and kibbeh, gomen, ayib',
      'በሚጥሚጣና በቅቤ የተዘጋጀ ክትፎ ከጎመንና ከአይብ ጋር',
    ),
    priceSantim: _b(1200),
    art: DishArt.kitfo,
    popular: true,
    prepMinutes: 12,
  ),
  MenuItem(
    id: 'm-tibs',
    categoryId: 'mains',
    name: const Bilingual('Shekla Tibs', 'ሸክላ ጥብስ'),
    description: const Bilingual(
      'Sizzling lamb, onion, rosemary, served in clay',
      'በሸክላ የሚቀርብ የበግ ጥብስ ከሽንኩርትና ከሮዝመሪ ጋር',
    ),
    priceSantim: _b(850),
    art: DishArt.tibs,
    prepMinutes: 14,
  ),
  MenuItem(
    id: 'm-pasta',
    categoryId: 'mains',
    name: const Bilingual('Pasta with Sauce', 'ፓስታ በሶስ'),
    description: const Bilingual(
      'Spaghetti in tomato and minced meat sauce',
      'በቲማቲምና በስጋ ሶስ የተዘጋጀ ስፓጌቲ',
    ),
    priceSantim: _b(380),
    art: DishArt.pasta,
    prepMinutes: 10,
  ),
  MenuItem(
    id: 'm-shiro',
    categoryId: 'fasting',
    name: const Bilingual('Shiro Tegabino', 'ሽሮ ተጋቢኖ'),
    description: const Bilingual(
      'Bubbling chickpea stew in a clay pot',
      'በሸክላ ድስት የሚፈላ የሽሮ ወጥ',
    ),
    priceSantim: _b(280),
    art: DishArt.shiro,
    fasting: true,
    popular: true,
    prepMinutes: 9,
  ),
  MenuItem(
    id: 'm-beyaynetu',
    categoryId: 'fasting',
    name: const Bilingual('Beyaynetu', 'በያይነቱ'),
    description: const Bilingual(
      'Fasting platter: misir, kik, gomen, atkilt, shiro',
      'ምስር፣ ክክ፣ ጎመን፣ አትክልትና ሽሮ በአንድ ላይ',
    ),
    priceSantim: _b(450),
    art: DishArt.beyaynetu,
    fasting: true,
    popular: true,
    prepMinutes: 8,
  ),
  MenuItem(
    id: 'm-buna',
    categoryId: 'hot',
    name: const Bilingual('Buna (Jebena)', 'ጀበና ቡና'),
    description: const Bilingual(
      'Traditional coffee from the clay jebena',
      'ከጀበና የሚቀዳ ባህላዊ ቡና',
    ),
    priceSantim: _b(60),
    art: DishArt.coffee,
    popular: true,
    prepMinutes: 3,
  ),
  MenuItem(
    id: 'm-macchiato',
    categoryId: 'hot',
    name: const Bilingual('Macchiato', 'ማኪያቶ'),
    description: const Bilingual(
      'Espresso with foamed milk',
      'ኤስፕሬሶ ከወተት አረፋ ጋር',
    ),
    priceSantim: _b(70),
    art: DishArt.macchiato,
    prepMinutes: 3,
  ),
  MenuItem(
    id: 'm-shai',
    categoryId: 'hot',
    name: const Bilingual('Spiced Tea', 'ሻይ በቅመም'),
    description: const Bilingual(
      'Black tea with cinnamon and clove',
      'ቀረፋና ቅርንፉድ ያለው ሻይ',
    ),
    priceSantim: _b(40),
    art: DishArt.tea,
    fasting: true,
    prepMinutes: 2,
  ),
  MenuItem(
    id: 'm-spris',
    categoryId: 'cold',
    name: const Bilingual('Spris Juice', 'ስፕሪስ ጭማቂ'),
    description: const Bilingual(
      'Layered avocado, mango and papaya',
      'የአቮካዶ፣ የማንጎና የፓፓያ ድብልቅ ጭማቂ',
    ),
    priceSantim: _b(180),
    art: DishArt.juice,
    fasting: true,
    popular: true,
    prepMinutes: 5,
  ),
  MenuItem(
    id: 'm-tej',
    categoryId: 'cold',
    name: const Bilingual('Tej (Honey Wine)', 'ጠጅ'),
    description: const Bilingual(
      'House honey wine in a berele',
      'በብርሌ የሚቀርብ የቤት ጠጅ',
    ),
    priceSantim: _b(250),
    art: DishArt.tej,
    prepMinutes: 2,
  ),
  MenuItem(
    id: 'm-ambo',
    categoryId: 'cold',
    name: const Bilingual('Ambo Mineral Water', 'አምቦ ውሃ'),
    description: const Bilingual(
      'Sparkling mineral water, 500 ml',
      'የማዕድን ውሃ፣ 500 ሚሊ',
    ),
    priceSantim: _b(50),
    art: DishArt.water,
    fasting: true,
    prepMinutes: 1,
  ),
];

List<DiningTable> demoTables() => [
  for (var i = 1; i <= 8; i++)
    DiningTable(
      id: 't$i',
      label: 'T$i',
      area: 'indoor',
      seats: i.isEven ? 4 : 2,
    ),
  for (var i = 9; i <= 13; i++)
    DiningTable(id: 't$i', label: 'T$i', area: 'terrace', seats: 4),
  DiningTable(id: 'v1', label: 'VIP 1', area: 'vip', seats: 8),
  DiningTable(id: 'v2', label: 'VIP 2', area: 'vip', seats: 6),
];

const demoAreaNames = {
  'indoor': Bilingual('Indoor', 'ውስጥ'),
  'terrace': Bilingual('Terrace', 'በረንዳ'),
  'vip': Bilingual('VIP', 'ቪአይፒ'),
};

final demoHourlySales = <int>[
  _b(1840),
  _b(3420),
  _b(2610),
  _b(1980),
  _b(5230),
  _b(7460),
  _b(4120),
  _b(2350),
  _b(2890),
  _b(3970),
  _b(6120),
  _b(4880),
];

List<StockItem> demoStock() => [
  StockItem(
    id: 'k-injera',
    name: const Bilingual('Injera', 'እንጀራ'),
    unit: const Bilingual('pcs', 'ቁጥር'),
    onHand: 46,
    par: 160,
  ),
  StockItem(
    id: 'k-teff',
    name: const Bilingual('Teff flour', 'የጤፍ ዱቄት'),
    unit: const Bilingual('kg', 'ኪ.ግ'),
    onHand: 38,
    par: 50,
  ),
  StockItem(
    id: 'k-berbere',
    name: const Bilingual('Berbere', 'በርበሬ'),
    unit: const Bilingual('kg', 'ኪ.ግ'),
    onHand: 2.5,
    par: 10,
  ),
  StockItem(
    id: 'k-coffee',
    name: const Bilingual('Coffee beans', 'የቡና ፍሬ'),
    unit: const Bilingual('kg', 'ኪ.ግ'),
    onHand: 7,
    par: 12,
  ),
  StockItem(
    id: 'k-beef',
    name: const Bilingual('Beef (kitfo cut)', 'ለክትፎ የሚሆን ስጋ'),
    unit: const Bilingual('kg', 'ኪ.ግ'),
    onHand: 9,
    par: 15,
  ),
  StockItem(
    id: 'k-chicken',
    name: const Bilingual('Chicken', 'ዶሮ'),
    unit: const Bilingual('birds', 'ዶሮ'),
    onHand: 3,
    par: 12,
  ),
  StockItem(
    id: 'k-onion',
    name: const Bilingual('Red onion', 'ቀይ ሽንኩርት'),
    unit: const Bilingual('kg', 'ኪ.ግ'),
    onHand: 24,
    par: 30,
  ),
  StockItem(
    id: 'k-oil',
    name: const Bilingual('Cooking oil', 'የምግብ ዘይት'),
    unit: const Bilingual('L', 'ሊትር'),
    onHand: 14,
    par: 20,
  ),
];

List<Expense> demoExpenses() => [
  Expense(
    id: 'e1',
    category: const Bilingual('Injera supply', 'የእንጀራ አቅርቦት'),
    supplier: 'Etenesh Injera',
    amountSantim: _b(3600),
    method: PayMethod.cash,
    daysAgo: 0,
  ),
  Expense(
    id: 'e2',
    category: const Bilingual('Meat', 'ስጋ'),
    supplier: 'Bole Butchery',
    amountSantim: _b(12400),
    method: PayMethod.cbeTransfer,
    daysAgo: 0,
  ),
  Expense(
    id: 'e3',
    category: const Bilingual('Spices', 'ቅመማ ቅመም'),
    supplier: 'Merkato Spice House',
    amountSantim: _b(4850),
    method: PayMethod.telebirr,
    daysAgo: 1,
  ),
  Expense(
    id: 'e4',
    category: const Bilingual('Utilities', 'መብራትና ውሃ'),
    supplier: 'EEU',
    amountSantim: _b(2730),
    method: PayMethod.cbeBirr,
    daysAgo: 2,
  ),
  Expense(
    id: 'e5',
    category: const Bilingual('Coffee', 'ቡና'),
    supplier: 'Yirgacheffe Roasters',
    amountSantim: _b(6200),
    method: PayMethod.cbeTransfer,
    daysAgo: 3,
  ),
];
