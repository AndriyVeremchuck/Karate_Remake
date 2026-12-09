import 'dart:math';

/// Дії бійця.
enum Act { idle, bow, dazed, punch, lunge, uppercut, kick, low, sweep, block, hit, fall, getup, roll, flykick, jump }

/// Параметри удару.
class Move {
  const Move(this.dur, this.hitAt, this.reach, {this.ignoresBlock = false, this.hitHeight = 90});
  final double dur; // повна тривалість
  final double hitAt; // момент влучання від початку (збігається з кадром, де кінцівка витягнута)
  final double reach;
  final bool ignoresBlock;
  final double hitHeight; // висота влучання над підлогою (px): від неї залежить зона, а від зони — бали
}

/// Зони влучання. Бали залежать від зони, а не від типу удару.
enum Zone { head, groin, torso, arm, leg }

const zonePoints = <Zone, double>{
  Zone.head: 0.75, // голова
  Zone.groin: 0.75, // пах
  Zone.torso: 0.5, // груди й живіт
  Zone.arm: 0.25, // рука
  Zone.leg: 0.25, // нога
};

const bodyHeight = 134.0; // зріст бійця в стійці (px)
const armBand = 6.0; // кінчик заглибився менше ніж на 6 px від краю дальності — зачепив лише передню руку

/// Зона за висотою влучання [h] (px над підлогою) і глибиною [depth] = дальність − відстань.
Zone zoneAt(double h, double depth) {
  if (h < bodyHeight * 0.40) return Zone.leg;
  if (h < bodyHeight * 0.52) return Zone.groin;
  if (depth < armBand) return Zone.arm;
  return h >= bodyHeight * 0.80 ? Zone.head : Zone.torso;
}

const moves = <Act, Move>{
  Act.punch: Move(0.25, 0.13, 90, hitHeight: 95), // груди
  Act.low: Move(0.30, 0.16, 90, hitHeight: 48), // по ногах
  Act.lunge: Move(0.35, 0.14, 100, hitHeight: 59), // у пах
  Act.uppercut: Move(0.40, 0.21, 65, hitHeight: 118), // у голову
  Act.kick: Move(0.40, 0.21, 95, hitHeight: 125), // у голову
  Act.flykick: Move(0.55, 0.15, 110, hitHeight: 70), // + висота стрибка: у голову
  Act.sweep: Move(0.50, 0.20, 100, ignoresBlock: true, hitHeight: 25), // по ногах
  Act.jump: Move(0.45, 9, 0), // прижок: підйом у повітря без удару (hitAt 9 — ніколи не б'є)
};

/// Подія бою (для звуків та інтерфейсу).
enum Ev { swing, hitHalf, hitFull, blocked, bonus, dce, dceHit, knockdown, roundEnd, matchEnd, roll, fly, dizzy, getup, tick, win, lose, roundStart, fight, stop, victory }

const rollDur = 0.6;
const getupDur = 0.4; // підводиться після падіння
const dazedDur = 1.0; // нокдаун «сидить із зірками»
const difficulty = 1.1; // складність +10%: швидший і частіший ШІ
const fallDur = 1.0; // падіння 0.5 с + лежить 0.5 с
const stopLie = 1.0; // скільки збитий лежить, поки арбітр не скаже «Fight!»
const bowDur = 0.5; // «Fight!»: обидва кланяються 0.5 с (кадр 27)
const freezeLen = 0.8; // поклін 0.5 с + 0.3 с у стійці, потім дозволено рух
const respawnFrac = 0.20; // точка появи: 20% ширини від краю (лівий зліва, правий справа)
const edgeMargin = 60.0; // межа арени (px від краю): гравці не заходять за межі екрана
const fallVariants = 2; // 0 — на спину (звичайний нокдаун), 1 — лицем донизу (лише останній)
const rollSpeed = 330.0;
const flySpeed = 260.0;

class Fighter {
  Fighter(this.x, this.facing);
  double x;
  int facing;
  double points = 0; // очки поточного раунду
  int rounds = 0; // виграні раунди
  Act act = Act.idle;
  double timer = 0; // скільки лишилось до кінця дії
  int fallVariant = 0; // який з нокдаунів показувати
  double elapsed = 0; // скільки триває дія
  bool dealt = false;
  bool stayDown = false; // вирішальний нокдаун: більше не встає
  String skin = 's'; // 's' — гравець, 'r' — червоний, 'b' — синій
  bool out = false; // збитий до кінця раунду (бій триває без нього)
  Act prevAct = Act.idle; // стан до кроку (щоб помітити зміну: підвівся тощо)
  double prevElapsed = 0;
  double laneDx = 0, laneDy = 0; // зсув малювання, щоб двоє суперників на одній відстані не зливались
  bool moving = false; // іде (для анімації ходьби)
  int walkDir = 1; // 1 — уперед (до противника), -1 — назад
  double walkPhase = 0; // фаза кроку: росте з пройденою відстанню

  bool get attacking => moves.containsKey(act);
  /// Присідає (сидіти): високі удари в голову проходять над ним.
  bool crouching = false;
  /// Удар у стрибку: бійця піднімається в повітря разом із ударом.
  bool air = false;
  /// Розбіг під час удару (нога/рука з розбігом), px/с.
  double dashSpeed = 0;
  bool get down => act == Act.fall || act == Act.getup || act == Act.dazed;
  int rollDir = 1; // напрям флягу: -1 вліво, 1 вправо
  bool get rolling => act == Act.roll;
  bool get locked => rolling || act == Act.flykick; // напрям фіксований
  bool get busy => attacking || act == Act.hit || down || rolling;
  bool get invulnerable => down || rolling;

  /// Висота над підлогою (стрибок).
  double get lift {
    final base = switch (act) {
      Act.flykick => sin(pi * (elapsed / moves[Act.flykick]!.dur).clamp(0, 1)) * 70,
      Act.roll => sin(pi * (elapsed / rollDur).clamp(0, 1)) * 50,
      Act.jump => sin(pi * (elapsed / moves[Act.jump]!.dur).clamp(0, 1)) * 62,
      _ => 0.0,
    };
    if (!air) return base;
    final dur = moves[act]?.dur ?? 0.4;
    return base + sin(pi * (elapsed / dur).clamp(0, 1)) * 42;
  }

  /// Горизонтальна швидкість у русі.
  double get velocity => switch (act) {
        Act.roll => rollDir * rollSpeed,
        Act.flykick => facing * flySpeed,
        _ => facing * dashSpeed,
      };

  void start(Act a, {bool air = false, bool dash = false}) {
    if (busy && !air) return;
    act = a;
    dealt = false;
    elapsed = 0;
    timer = a == Act.roll ? rollDur : moves[a]?.dur ?? 0;
    this.air = air && moves.containsKey(a);
    dashSpeed = dash ? (a == Act.punch ? 120 : 190) : 0;
    crouching = false;
  }

  /// Стояти/сидіти: присідає, якщо немає блоку й немає зайнятості.
  void setCrouch(bool on) {
    if (busy) return;
    crouching = on && act != Act.block;
  }

  void setBlock(bool on) {
    if (busy) return;
    act = on ? Act.block : Act.idle;
  }

  void stun(Act a, double t) {
    act = a;
    timer = t;
    elapsed = 0;
    dealt = false;
  }

  void tick(double dt) {
    elapsed += dt;
    if (timer > 0) {
      timer -= dt;
      if (timer <= 0) {
        if (act == Act.fall) {
          if (!stayDown) stun(Act.getup, getupDur);
        } else if (act == Act.dazed) {
          if (!stayDown) act = Act.idle;
        } else {
          act = Act.idle;
        }
      }
    }
  }
}

/// Стилі суперника.
enum Style { aggressive, defensive, kicker, trickster }

/// Тактика пари суперників (3-й рівень): міняється кожен раунд, щоб бій не сходив
/// до одного сценарію. A — перший суперник, B — другий.
enum PairPlan {
  aPressBFlank, // A тисне зблизька, B бере фланг
  aFlankBPress, // ролі міняються: A фланкує, B тисне
  bothPress, // обидва тиснуть по черзі
}

/// Опис суперника рівня: стиль бою, колір ('r' червоний, 'b' синій) і множник складності.
class EnemySpec {
  const EnemySpec(this.style, this.skin, {this.diff = difficulty});
  final Style style;
  final String skin;
  final double diff;
}

/// ШІ суперника. Складність (diff) лінійно піднімає і швидкість, і «інтелект»:
/// на низькому рівні — базові реакції, на вищих — покарання, підсічка проти блоку,
/// різноманітність ударів і координація з союзником.
class Ai {
  Ai(this.style, {Random? rnd, this.diff = difficulty}) : rnd = rnd ?? Random();
  final Style style;
  final Random rnd;
  final double diff; // множник складності цього суперника (швидкість ходьби, частота ударів, реакції)
  double cd = 1;
  double reactCd = 0; // щоб не реагувати на кожен кадр
  double retreat = 0; // скільки ще відходить назад

  /// Шанс відреагувати на удар гравця (блок, відхід, перекат): росте зі складністю.
  double get reactChance => (0.25 + 0.35 * (diff - 1)).clamp(0.0, 0.85);

  /// Шанс покарати гравця в момент його відновлення після удару: росте зі складністю.
  /// Фланкер карає агресивніше — це його роль.
  double get punishChance {
    final base = (0.05 + 0.45 * (diff - 1)).clamp(0.0, 0.7);
    return flank ? (base * 1.6).clamp(0.0, 0.9) : base;
  }

  /// Шанс застосувати підсічку, коли гравець довго тримає блок: росте зі складністю.
  double get antiBlockChance {
    final base = (0.05 + 0.6 * (diff - 1)).clamp(0.0, 0.85);
    return flank ? (base * 1.4).clamp(0.0, 0.95) : base;
  }

  /// Стильова робоча дистанція (px) і чи відступає надто близько:
  /// агресивний тисне ближче, кікер тримає відстань для ударів ногами.
  (double range, bool backsOff) get spacing => flank
      ? (flankRange, true)
      : switch (style) {
          Style.aggressive => (60.0, false),
          Style.defensive => (74.0, true),
          Style.kicker => (84.0, false),
          Style.trickster => (68.0, true),
        };

  /// Роль у парі: фланкує (тримає дистанцію й карає в відновлення) чи тисне.
  bool flank = false;

  /// Дистанція фланкера: поза зростанням кулака (90), але в межах випаду (100) —
  /// тож гравець мусить сам підійти й ударити випадом.
  static const flankRange = 100.0;

  /// Скільки часу гравець тримає блок (для підсічки).
  double playerBlockTime = 0;
  /// Чи вже кидали кубик на покарання в поточному вікні вразливості гравця.
  bool _punishTried = false;
  /// Попередня дія — щоб не повторювати ту саму двічі поспіль (різноманітність).
  Act? _lastAct;

  /// Швидкий удар для покарання: кулак, а якщо не дістає — випад.
  /// Не повторює попередній удар (щоб не було двох однакових поспіль).
  Act? _fastMove(double dist) {
    final canPunch = dist <= moves[Act.punch]!.reach;
    final canLunge = dist <= moves[Act.lunge]!.reach;
    if (canPunch && _lastAct != Act.punch) return Act.punch;
    if (canLunge && _lastAct != Act.lunge) return Act.lunge;
    if (canPunch) return Act.punch;
    if (canLunge) return Act.lunge;
    return null;
  }

  /// Вплив травм на поведінку (DCE v1.0): поранений суперник захищається гірше —
  /// імовірність відреагувати на удар гравця падає на 30%.
  double reactChanceFor(Fighter me) => reactChance * (me.points >= 1.0 ? 0.7 : 1.0);

  /// Дія для суперника; null — нічого. [dist] — відстань до гравця, [player] — гравець (для реакцій),
  /// [allyEngaged] — союзник уже б'є (координація, 3-й рівень).
  Act? decide(double dt, double dist, Fighter me, {Fighter? player, bool allyEngaged = false}) {
    cd -= dt;
    reactCd -= dt;
    retreat -= dt;
    if (me.busy) return null;

    // Скільки гравець тримає блок — за цим рахуємо підсічку
    if (player != null) {
      playerBlockTime = player.act == Act.block ? playerBlockTime + dt : 0;
    }

    // Реакція на удар гравця, що замахнувся і ще не влучив
    if (player != null && reactCd <= 0 && player.attacking && !player.dealt) {
      final m = moves[player.act]!;
      if (dist <= m.reach + 25 && player.elapsed < m.hitAt) {
        reactCd = 0.4;
        if (rnd.nextDouble() < reactChanceFor(me)) {
          final r = rnd.nextDouble();
          final sweep = player.act == Act.sweep; // підсічку блок не зупиняє
          if (!sweep && r < 0.55) {
            _lastAct = Act.block;
            return Act.block;
          }
          if (r < 0.85) {
            retreat = 0.3; // відступити з-під удару
            return null;
          }
          _lastAct = Act.roll; // перекат геть (невразливий)
          return Act.roll;
        }
      }
    }

    // Покарання: гравець відновлюється після свого удару — б'ємо негайно, не чекаючи паузи
    if (player != null && player.act == Act.hit) {
      if (!_punishTried && !allyEngaged && rnd.nextDouble() < punishChance) {
        _punishTried = true;
        final fast = _fastMove(dist);
        if (fast != null) {
          cd = 0.5;
          _lastAct = fast;
          return fast;
        }
      }
    } else {
      _punishTried = false;
    }

    if (cd > 0) return null;

    // Координація: поки б'є союзник, цей суперник чекає (дистанцію все одно тримає)
    if (allyEngaged) return null;

    // Підсічка проти блоку, що тримається надто довго: блок її не зупиняє
    if (player != null && _lastAct != Act.sweep && playerBlockTime > 1.0 && rnd.nextDouble() < antiBlockChance) {
      if (dist <= moves[Act.sweep]!.reach) {
        cd = 0.7;
        _lastAct = Act.sweep;
        return Act.sweep;
      }
    }

    // Обираємо лише удари, що дістають на цій відстані; ваги залежать від стилю
    const order = [Act.punch, Act.lunge, Act.uppercut, Act.kick, Act.low, Act.sweep, Act.flykick, Act.block, Act.roll];
    // Базовий темп атак у стилях вирівняно: частоту задає diff (рівень складності),
    // а стиль відрізняється тим, ЯК б'є (ваги ударів) і дистанцією. Інакше стиль
    // з власним темпом глушив би лінійну сходинку складності.
    final (hold, w) = switch (style) {
      Style.aggressive => (0.42, [4, 3, 1, 3, 1, 1, 1, 1, 0]),
      Style.defensive => (0.62, [2, 1, 1, 1, 1, 1, 0, 5, 1]),
      Style.kicker => (0.50, [1, 1, 0, 5, 1, 2, 3, 1, 0]),
      Style.trickster => (0.45, [2, 2, 1, 2, 2, 3, 2, 2, 2]),
    };
    final weights = <double>[];
    for (var i = 0; i < order.length; i++) {
      final a = order[i];
      final m = moves[a];
      var ok = true;
      if (m != null && m.reach < dist - 4) ok = false; // не дістає
      if ((a == Act.roll || a == Act.block) && dist > 150) ok = false; // блок і перекат — лише поруч із гравцем
      weights.add(ok ? w[i].toDouble() : 0.0);
    }
    // Різноманітність: не повторюємо попередній удар, якщо є альтернатива
    if (_lastAct != null) {
      final idx = order.indexOf(_lastAct!);
      if (idx >= 0 && weights[idx] > 0) {
        final saved = weights[idx];
        weights[idx] = 0;
        if (weights.fold<double>(0, (s, x) => s + x) <= 0) weights[idx] = saved; // іншого немає
      }
    }
    var total = weights.fold<double>(0, (s, x) => s + x);
    if (total <= 0) return null; // нікого дістати: чекаємо, затримку не витрачаємо
    cd = (hold + rnd.nextDouble() * 0.8) / diff;
    var r = rnd.nextDouble() * total;
    for (var i = 0; i < order.length; i++) {
      r -= weights[i];
      if (r < 0 && weights[i] > 0) {
        _lastAct = order[i];
        return order[i];
      }
    }
    // страховка (розбіжність округлення): беремо перший доступний удар, щоб не повторити попередній
    for (var i = 0; i < order.length; i++) {
      if (weights[i] > 0) {
        _lastAct = order[i];
        return order[i];
      }
    }
    return null;
  }
}

/// Один поєдинок: раунди до 2 перемог, очки (пів/цілий бал) до 2 у раунді.
class Bout {
  Bout({
    Style style = Style.aggressive,
    List<EnemySpec>? enemySpecs,
    Random? rnd,
    this.width = 800,
    this.readyTime = 0,
    this.dazedChance = 0.5,
    this.collisionPause = 0,
    this.roundsPerMatch = 3,
    this.dceChance = 0.05,
    Random? dceRnd,
  })  : _dceRnd = dceRnd ?? Random(),
        p = Fighter(width * respawnFrac, 1),
        enemies = [
          for (final (i, sp) in (enemySpecs ?? [EnemySpec(style, _skinOf(style))]).indexed)
            Fighter(enemyX(i, width), -1)
              ..skin = sp.skin
              ..laneDx = i == 0 ? 0 : 24
              ..laneDy = i == 0 ? 0 : 14,
        ],
        ais = [
          for (final sp in enemySpecs ?? [EnemySpec(style, _skinOf(style))]) Ai(sp.style, rnd: rnd, diff: sp.diff),
        ],
        ready = readyTime {
    _assignPlan(); // тактика пари на перший раунд
    if (readyTime > 0) events.add(Ev.roundStart);
  }

  static String _skinOf(Style st) => (st == Style.aggressive || st == Style.kicker) ? 'r' : 'b';

  /// Точка появи суперника: усі праворуч; перший у 20% від краю, другий ще правіше.
  static double enemyX(int i, double w) => i == 0 ? w * (1 - respawnFrac) : min(w * 0.90, w - edgeMargin);

  final double collisionPause; // налагодження: пауза (с) при кожній колізії; 0 — вимкнено
  double hitFreeze = 0; // скільки ще триває пауза колізії
  final _deferred = <void Function()>[]; // наслідки ударів, що чекають кінця паузи колізії
  double collisionX = 0; // точка останньої колізії: x у світі
  double collisionH = 0; // і висота над підлогою
  Zone lastZone = Zone.torso; // зона останнього влучання
  Fighter? collisionBy; // хто вдарив (точку колізії малюємо по кінчику його кінцівки)
  final double dazedChance; // шанс нокдауну «сидить із зірками» (інакше падає на спину)
  final double readyTime; // пауза перед боєм: арбітр говорить «Fight!»
  double ready; // скільки ще чекаємо
  double fightCall = 0; // показ напису FIGHT!

  final Fighter p;
  final List<Fighter> enemies;
  final List<Ai> ais;
  /// Скільки раундів у матчі: рівно 3, граються всі три.
  final int roundsPerMatch;
  int roundsPlayed = 0;
  /// Бали кожного зіграного раунду: (бали гравця, бали суперника).
  final roundResults = <(double, double)>[];

  // ---- DCE v1.0 (затверджені параметри) ----
  /// Базовий шанс потужного прийому 0% — випадкових DCE немає. Ідеальний блок
  /// (гравець втримав удар суперника) додає +5% шансу. Потужний прийом — один за раунд.
  final double dceChance;
  final Random _dceRnd;
  bool dceArmed = false; // у гравця готовий потужний прийом (наступний удар ×2)
  bool dceFired = false; // потужний прийом уже видано цього раунду
  Fighter? lastEnemyHit; // суперник, по якому влучив гравець востаннє

  Fighter get e => enemies.first;
  Ai get ai => ais.first;
  late final List<Fighter> all = [p, ...enemies];

  /// Очки всіх суперників разом проти гравця.
  double get ePoints => enemies.fold(0.0, (sum, f) => sum + f.points);

  /// Найближчий до гравця суперник.
  Fighter get nearest {
    Fighter? best;
    for (final f in enemies) {
      if (f.out) continue;
      if (best == null || (f.x - p.x).abs() < (best.x - p.x).abs()) best = f;
    }
    return best ?? enemies.first;
  }

  bool get playerWonMatch => p.rounds > e.rounds;

  /// Вирішальний раунд: той, у якому матч було вирішено (остання перемога переможця).
  /// Саме його бали показуються в підсумку: 3:0, 3:1, 3:2 — три варіанти перемоги.
  (double, double)? get decidingRound {
    if (roundResults.isEmpty) return null;
    final playerWon = p.rounds > e.rounds;
    final enemyWon = e.rounds > p.rounds;
    for (var i = roundResults.length - 1; i >= 0; i--) {
      final (pp, ep) = roundResults[i];
      if (playerWon && pp > ep) return roundResults[i];
      if (enemyWon && ep > pp) return roundResults[i];
    }
    return roundResults.last; // усі раунди нічиї
  }
  double width;
  double roundTime = roundLength;
  double pause = 0;
  double pauseElapsed = 0;
  bool _bowed = false;
  bool stopping = false; // арбітр зупинив бій після нокдауну
  double stopElapsed = 0;
  bool _stopPending = false;
  bool _recover = false; // після «Stop» чекаємо «Fight!», щоб збитий підвівся
  double freeze = 0; // пауза після «Fight!»: рух ще заборонено
  Fighter? winner; // переможець раунду
  static const pauseLen = 2.2;
  bool matchOver = false;
  String msg = '';
  final events = <Ev>[];

  static const roundLength = 60.0;
  static const pointsToWin = 3.0; // 3 кола рейтингу, кожне ділиться навпіл (½ бала)

  /// Тактики пари за раундами: на 3-му рівні стратегія міняється щонорд.
  static const pairPlans = [PairPlan.aPressBFlank, PairPlan.aFlankBPress, PairPlan.bothPress];

  /// Призначити ролі парі на поточний раунд (фланк/тиск).
  void _assignPlan() {
    if (ais.length < 2) {
      for (final a in ais) {
        a.flank = false;
      }
      return;
    }
    final plan = pairPlans[roundsPlayed % pairPlans.length];
    for (var i = 0; i < ais.length; i++) {
      ais[i].flank = switch (plan) {
        PairPlan.aPressBFlank => i == 1,
        PairPlan.aFlankBPress => i == 0,
        PairPlan.bothPress => false,
      };
    }
  }

  /// Негайно виконати дію гравця.
  void playerAct(Act a, {int? dir, bool air = false, bool dash = false}) {
    if (pause > 0 || matchOver || ready > 0 || stopping || freeze > 0 || hitFreeze > 0) return;
    if (a == Act.roll) {
      if (!p.busy) {
        p.rollDir = dir ?? p.facing;
        events.add(Ev.roll);
      }
      p.start(a);
    } else if (moves.containsKey(a)) {
      if (a == Act.jump) {
        // прижок: поки не злетів — не перезапускаємо (інакше стрибок повторюється)
        if (!p.busy) {
          events.add(Ev.fly);
          p.start(a);
        }
        return;
      }
      // удар під час прижку — виконується в повітря
      final airborne = p.act == Act.jump;
      if (!p.busy || airborne) events.add(a == Act.flykick ? Ev.fly : Ev.swing);
      p.start(a, air: airborne, dash: dash);
    }
  }

  /// Точки появи: гравець у 20% від лівого краю, перший суперник у 20% від правого.
  void respawn() {
    p.x = width * respawnFrac;
    p.facing = 1;
    for (var i = 0; i < enemies.length; i++) {
      if (enemies[i].out) continue; // збитий сидить на місці до кінця раунду
      enemies[i].x = enemyX(i, width);
      enemies[i].facing = -1;
    }
  }

  /// «Fight!»: усі на своїх місцях.
  void _finishRecover() {
    _recover = false;
    respawn();
    for (final a in ais) {
      a.cd = 0.6;
    }
  }

  /// «Fight!»: обидва кланяються 0.5 с, потім повертаються в стійку.
  void _bowBoth() {
    for (final f in all) {
      if (f.out) continue; // збитий лишається збитим
      f.stayDown = false;
      f.act = Act.bow;
      f.timer = bowDur;
      f.elapsed = 0;
      f.dealt = false;
    }
    freeze = freezeLen;
  }

  void resetRound() {
    _recover = false;
    freeze = 0;
    hitFreeze = 0;
    _deferred.clear();
    winner = null;
    stopping = false;
    _stopPending = false;
    _bowed = false;
    pauseElapsed = 0;
    lastEnemyHit = null;
    dceArmed = false;
    dceFired = false;
    _assignPlan(); // тактика пари міняється щонорд
    for (final f in all) {
      f
        ..out = false
        ..stayDown = false
        ..points = 0
        ..act = Act.idle
        ..timer = 0;
    }
    respawn();
    roundTime = roundLength;
    msg = '';
    ready = readyTime;
    events.add(Ev.roundStart);
  }

  void restartMatch() {
    p.rounds = 0;
    for (final f in enemies) {
      f.rounds = 0;
    }
    roundsPlayed = 0;
    roundResults.clear();
    matchOver = false;
    pause = 0;
    resetRound();
  }

  /// Спроба удару [a] по [d].
  void strike(Fighter a, Fighter d) {
    final m = moves[a.act];
    if (m == null || a.dealt || a.elapsed < m.hitAt) return;
    if ((a.x - d.x).abs() > m.reach) return;
    if (d.invulnerable) return; // лежачого і тих, хто в кувирку, не б'ють
    // присідає — високі удари (у голову) проходять над ним
    if (d.crouching && m.hitHeight + a.lift >= bodyHeight * 0.80) return;
    a.dealt = true;
    // точка колізії: перед тілом того, кого б'ють, на висоті удару
    collisionBy = a;
    collisionX = d.x - a.facing * 14;
    collisionH = m.hitHeight + a.lift;
    final zone = zoneAt(collisionH, m.reach - (a.x - d.x).abs());
    lastZone = zone;
    if (collisionPause > 0) {
      // налагодження: показуємо колізію ДО кадру реакції, ефект удару застосуємо після паузи
      hitFreeze = max(hitFreeze, collisionPause);
      _deferred.add(() => _applyHit(a, d, m, zone));
    } else {
      _applyHit(a, d, m, zone);
    }
  }

  /// Наслідки влучання: блок, очки за зону, реакція на удар або нокдаун.
  void _applyHit(Fighter a, Fighter d, Move m, Zone zone) {
    // DCE v1.0: потужний прийом проходить крізь блок і подвоює очки
    final empowered = a == p && dceArmed;
    if (d.act == Act.block && !m.ignoresBlock && !empowered) {
      d.x += a.facing * 8;
      events.add(Ev.blocked);
      // DCE v1.0: ідеальний блок (гравець втримав удар) — окремий сигнал
      if (d == p) {
        events.add(Ev.bonus);
        _rollDce();
      }
      return;
    }
    final gain = zonePoints[zone]! * (empowered ? 2 : 1);
    if (empowered) {
      dceArmed = false; // потужний прийом витрачено
      events.add(Ev.dceHit);
    }
    final before = a == p ? p.points : ePoints; // очки сторони, що б'є
    a.points += gain;
    final after = a == p ? p.points : ePoints;
    if (a == p) lastEnemyHit = d;
    d.x += a.facing * 15;
    // нокдаун прив'язаний лише до очок: вмикається, коли в бійця набралось 1.5 бала поразки,
    // і не залежить від того, яким ударом
    final half = pointsToWin / 2;
    final crossedHalf = before < half && after >= half && after < pointsToWin;
    // коли суперників двоє, збитий суперник вибуває до кінця раунду, а бій триває без зупинки
    final dropsOut = crossedHalf && d != p && enemies.length > 1;
    if (crossedHalf) {
      if (dropsOut) {
        d.out = true;
      } else {
        _stopPending = true; // арбітр зупинить бій
      }
      d.stayDown = true; // лежить, поки арбітр не скаже «Fight!» (або до кінця раунду)
      if (ai.rnd.nextDouble() < dazedChance) {
        // випадковий вид нокдауну (не залежить від удару): сидить приголомшений, над головою зірки
        d.stun(Act.dazed, dazedDur);
        events
          ..add(Ev.knockdown)
          ..add(Ev.dizzy);
      } else {
        d.fallVariant = 0; // падає на спину, зірок немає
        d.stun(Act.fall, fallDur);
        events.add(Ev.knockdown);
      }
    } else {
      d.stun(Act.hit, 0.25);
      events.add(gain >= 0.75 ? Ev.hitFull : Ev.hitHalf);
    }
  }

  /// DCE v1.0: ідеальний блок додає +5% шансу на потужний бонусний прийом
  /// (базовий шанс 0%). Видається не більше одного потужного прийому за раунд.
  void _rollDce() {
    if (dceFired) return;
    if (_dceRnd.nextDouble() >= dceChance) return;
    dceFired = true;
    dceArmed = true;
    events.add(Ev.dce);
  }

  void update(double dt, {required double moveDir, required bool block, bool crouch = false}) {
    if (hitFreeze > 0) {
      hitFreeze -= dt;
      if (hitFreeze <= 0) {
        // кінець паузи колізії: тепер показуємо реакцію на удар
        for (final f in _deferred) {
          f();
        }
        _deferred.clear();
      }
      return;
    }
    for (final f in all) {
      f.moving = false;
    }
    if (fightCall > 0) fightCall -= dt;
    if (matchOver && pause <= 0) return;
    if (pause > 0) {
      pause -= dt;
      pauseElapsed += dt;
      for (final f in all) {
        f.tick(dt); // анімація (падіння) триває і під час паузи
      }
      if (!_bowed && pauseElapsed >= 0.5) {
        _bowed = true; // через 0.5 с арбітр кричить «Victory!»
        if (winner != null) events.add(Ev.victory);
      }
      if (pause <= 0 && !matchOver) resetRound();
      return;
    }
    if (stopping) {
      // арбітр зупинив бій: збитий лежить, не встає до команди «Fight!»
      stopElapsed += dt;
      for (final f in all) {
        f.tick(dt);
      }
      if (stopElapsed >= stopLie) {
        stopping = false;
        _recover = true;
        ready = readyTime; // арбітр піднімає руку, збитий ще лежить
        if (readyTime <= 0) {
          fightCall = 0.3;
          events.add(Ev.fight);
          _finishRecover();
          _bowBoth();
        }
      }
      return;
    }
    if (ready > 0) {
      ready -= dt;
      for (final f in all) {
        f.tick(dt);
      }
      if (ready <= 0) {
        ready = 0;
        fightCall = 0.3; // скільки арбітр опускає руку
        events.add(Ev.fight);
        if (_recover) _finishRecover();
        _bowBoth(); // пауза після «Fight!»: поклін, стійка, рух
      }
      return;
    }
    if (freeze > 0) {
      freeze -= dt;
      for (final f in all) {
        f.tick(dt);
      }
      return;
    }
    roundTime -= dt;
    if (roundTime <= 5 && roundTime > 0 && (roundTime + dt).ceil() != roundTime.ceil()) events.add(Ev.tick);
    if (!p.busy) {
      p.setBlock(block);
      p.setCrouch(crouch);
      if (!block && !p.crouching && moveDir != 0) {
        final dx = moveDir * 220 * dt;
        p.x += dx;
        p.moving = true;
        p.walkDir = (moveDir > 0) == (p.facing > 0) ? 1 : -1;
        p.walkPhase += dx.abs() / 28; // один кадр кроку на ~28 px
      }
    }
    for (var i = 0; i < enemies.length; i++) {
      final en = enemies[i], a = ais[i];
      final dist = (en.x - p.x).abs();
      final away = en.x > p.x ? 1 : -1; // напрям «від гравця»
      final (want, backsOff) = a.spacing; // стильова робоча дистанція
      if (a.retreat > 0 && !en.busy && en.act != Act.block) {
        final dx = 150 * a.diff * dt; // відступ з-під удару
        en.x += away * dx;
        en.moving = true;
        en.walkDir = -1;
        en.walkPhase += dx / 28;
      } else if (!en.busy && en.act != Act.block && dist > want) {
        final dx = 120 * a.diff * dt;
        en.x -= dx * away;
        en.moving = true;
        en.walkDir = 1; // суперник іде до гравця
        en.walkPhase += dx / 28;
      } else if (backsOff && !en.busy && en.act != Act.block && dist < want - 18) {
        final dx = 90 * a.diff * dt; // надто близько — трохи відступає
        en.x += away * dx;
        en.moving = true;
        en.walkDir = -1;
        en.walkPhase += dx / 28;
      }
      // Координація (3-й рівень): поки б'є один суперник, другий не атакує
      final allyEngaged = enemies.any((o) => o != en && o.attacking);
      final d = a.decide(dt, dist, en, player: p, allyEngaged: allyEngaged);
      if (d != null) {
        if (d == Act.block) {
          en.act = Act.block;
          en.timer = 0.5;
        } else if (d == Act.roll) {
          en.rollDir = away; // перекат від гравця
          en.start(Act.roll);
          events.add(Ev.roll);
        } else if (dist <= 110) {
          events.add(d == Act.flykick ? Ev.fly : Ev.swing);
          en.start(d);
        }
      }
      if (en.act == Act.block) {
        en.timer -= dt;
        if (en.timer <= 0) en.act = Act.idle;
      }
    }
    p.x += p.velocity * dt;
    for (final en in enemies) {
      en.x += en.velocity * dt;
    }
    final target = nearest;
    if (!p.locked) p.facing = p.x < target.x ? 1 : -1;
    for (final en in enemies) {
      if (!en.locked) en.facing = p.x < en.x ? -1 : 1;
    }
    strike(p, target);
    for (final en in enemies) {
      strike(en, p);
    }
    for (final f in all) {
      f.prevAct = f.act;
      f.prevElapsed = f.elapsed;
    }
    for (final f in all) {
      if (f.act != Act.block || f == p) f.tick(dt);
    }
    for (final f in all) {
      _watch(f, f.prevAct, f.prevElapsed);
    }
    for (final f in all) {
      f.x = f.x.clamp(edgeMargin, width - edgeMargin);
    }
    final stopWanted = _stopPending;
    _stopPending = false;
    _checkRound();
    if (stopWanted && pause <= 0) {
      stopping = true;
      stopElapsed = 0;
      events.add(Ev.stop);
    }
  }

  void _watch(Fighter f, Act pa, double pe) {
    if ((pa == Act.getup || pa == Act.dazed) && f.act == Act.idle) events.add(Ev.getup);
  }

  void _checkRound() {
    final ep = ePoints;
    final over = p.points >= pointsToWin || ep >= pointsToWin || roundTime <= 0;
    if (!over) return;
    if (p.points == ep) {
      msg = 'НІЧИЯ';
    } else {
      final pw = p.points > ep;
      (pw ? p : e).rounds++;
      msg = pw ? 'ТИ ПЕРЕМІГ РАУНД!' : 'ПРОГРАВ РАУНД';
    }
    events.add(Ev.roundEnd);
    roundsPlayed++;
    roundResults.add((p.points, ep));
    // матч: рівно 3 раунди — після третього показуємо підсумок
    if (roundsPlayed >= roundsPerMatch) {
      matchOver = true;
      final won = p.rounds > e.rounds;
      msg = won ? 'ПЕРЕМОГА В МАТЧІ!' : (p.rounds < e.rounds ? 'ПОРАЗКА В МАТЧІ' : 'НІЧИЯ В МАТЧІ');
      events.add(Ev.matchEnd);
      events.add(won ? Ev.win : Ev.lose);
    }
    pauseElapsed = 0;
    _bowed = false;
    final pWon = p.points > ep;
    final eWon = ep > p.points;
    final Fighter? loser = pWon ? (lastEnemyHit ?? e) : (eWon ? p : null);
    winner = pWon ? p : (eWon ? e : null);
    final byPoints = p.points >= pointsToWin || ep >= pointsToWin;
    if (loser != null && byPoints) {
      // раунд завершено очками: останній нокдаун — падає лицем донизу й не встає
      if (loser.act != Act.fall) {
        loser.stun(Act.fall, fallDur);
        events.add(Ev.knockdown);
      }
      loser.stayDown = true;
      loser.fallVariant = 1;
    }
    pause = pauseLen;
  }
}
