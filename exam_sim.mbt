///|
/// 模拟考场：按标签配比与目标难度从卡组智能组卷，走限时作答流程，自动评分、
/// 按知识点归因失分（哪类知识点丢分最多），并生成考后补救复习计划。
///
/// 公开函数清单：
/// - `PaperRule::new` / `PaperSpec::new`：单条组卷规则 / 整卷规格
/// - `Deck::build_paper`：智能组卷（同一种子结果可复现）
/// - `ExamPaper::size` / `ExamPaper::full_score` / `ExamPaper::duration`
///   / `ExamPaper::start`
/// - `ExamSession::total` / `ExamSession::answered` / `ExamSession::unanswered`
///   / `ExamSession::current` / `ExamSession::time_left` / `ExamSession::is_over`
///   / `ExamSession::tick` / `ExamSession::answer` / `ExamSession::skip`
///   / `ExamSession::finish`
/// - `ExamResult::score_rate` / `ExamResult::top_loss_tag`
///   / `ExamResult::tag_loss_of` / `ExamResult::remedial_plan`
///   / `ExamResult::to_text`
/// - `RemedialPlan::to_text`
///
/// 与现有模块的关系：
/// - 只读 `Card`（card.mbt）的现有字段，不新增字段、不改动任何现有公开 API；
/// - 组卷的风险项直接复用 `Card::retrievability`（fsrs.mbt），难度优先取 FSRS
///   的 `difficulty`；本文件的 `card_hardness` 同时被 card_quality.mbt 复用；
/// - `ExamSession::finish` 会调用 sm2.mbt 的 `Card::review`，把得分率低于 60%
///   的题目（含超时未答题）打进错题本。Card 是引用语义，所以交卷后卡组状态
///   立即进入抢救队列，与错题本 / 抽卡 / 学习分析自动打通；
/// - `ExamResult::remedial_plan` 的单卡复习量由 exam.mbt 的
///   `reviews_to_mastery` 逐卡模拟 FSRS 排期得出，与 `Deck::exam_plan`
///   同源（同一调度器、同一掌握口径），不再用经验系数。

///|
/// 单条组卷规则：某个标签（知识点）出几题、每题几分。
pub struct PaperRule {
  tag : String
  count : Int32
  score : Int32
}

///|
/// 新建组卷规则；题量负数按 0 处理，每题分数至少 1 分。
pub fn PaperRule::new(tag : String, count : Int32, score : Int32) -> PaperRule {
  let c = if count < 0 { 0 } else { count }
  let s = if score < 1 { 1 } else { score }
  { tag, count: c, score: s, }
}

///|
/// 整卷规格：规则列表 + 目标难度 + 每题限时（分钟）。
/// `target_difficulty` 取 1-10，越大越倾向抽难题。
pub struct PaperSpec {
  rules : Array[PaperRule]
  target_difficulty : Double
  minutes_per_card : Int32
}

///|
/// 新建整卷规格；目标难度限制在 1-10，每题限时至少 1 分钟。
pub fn PaperSpec::new(
  rules : Array[PaperRule],
  target_difficulty : Double,
  minutes_per_card : Int32,
) -> PaperSpec {
  let d = if target_difficulty < 1.0 {
    1.0
  } else if target_difficulty > 10.0 {
    10.0
  } else {
    target_difficulty
  }
  let m = if minutes_per_card < 1 { 1 } else { minutes_per_card }
  { rules, target_difficulty: d, minutes_per_card: m, }
}

///|
/// 卡片标签拆分：空格分隔，兼容 anki.mbt 导出的标签列写法。
fn card_tags(card : Card) -> Array[String] {
  let tags : Array[String] = []
  for t in card.tags.split(" ") {
    let tag = t.trim().to_owned()
    if tag != "" {
      tags.push(tag)
    }
  }
  tags
}

///|
/// 卡片是否带某个标签。
fn has_tag(card : Card, tag : String) -> Bool {
  let want = tag.trim().to_owned()
  let mut found = false
  if want != "" {
    for t in card_tags(card) {
      if t == want {
        found = true
      }
    }
  }
  found
}

///|
/// 没有任何标签的卡片在归因表里的名字。
fn untagged_label() -> String {
  "未标签"
}

///|
/// 卡片是否属于归因表里的某一项（「未标签」匹配没有任何标签的卡片）。
fn matches_loss_tag(card : Card, tag : String) -> Bool {
  if tag == untagged_label() {
    card_tags(card).length() == 0
  } else {
    has_tag(card, tag)
  }
}

///|
/// 卡片难度估计（1-10）。优先用 FSRS 维护的 `difficulty`；没有 FSRS 状态时，
/// 由遗忘次数、最近一次自评、ease factor 与连续答对次数推出可解释的估计值：
/// 基准 3.0，每次遗忘 +1.2，最近一次没答对 +1.0，ease 每低于 2.5 一点 +2.0，
/// 每次连续答对 -0.3，结果限制在 1-10。card_quality.mbt 复用本函数。
fn card_hardness(card : Card) -> Double {
  if card.difficulty > 0.0 {
    card.difficulty
  } else {
    let ease_gap = 2.5 - card.ease
    let penalty = if card.last_grade >= 0 && card.last_grade < 3 {
      1.0
    } else {
      0.0
    }
    let ease_bonus = if ease_gap > 0.0 { ease_gap * 2.0 } else { 0.0 }
    let lapse_bonus = card.lapses.to_double() * 1.2
    let rep_penalty = card.repetitions.to_double() * 0.3
    let est = 3.0 + lapse_bonus + penalty + ease_bonus - rep_penalty
    if est < 1.0 {
      1.0
    } else if est > 10.0 {
      10.0
    } else {
      est
    }
  }
}

///|
/// 组卷风险分（0-1）：越可能被考倒的卡片越应该出现在卷子上。
/// 没学过的卡片按 0.6 计（未知风险，不与「已经忘光了」的卡抢位次）；
/// 已复习过的卡片用 1 - 可提取性。
fn risk_score(card : Card, today : Int32) -> Double {
  if card.last_review_day < 0 {
    0.6
  } else {
    let r = card.retrievability(today)
    if r < 0.0 {
      1.0
    } else if r > 1.0 {
      0.0
    } else {
      1.0 - r
    }
  }
}

///|
/// 稳定的伪随机扰动（0-0.99）：只由卡片内容与复习计数决定，因此同一副卡组、
/// 同一颗种子组出的卷子完全一致（可复现、可写测试）。与 `Deck::draw` 不同，
/// 负数先做 `-(x + 1)` 平移再取模，保证下标 / 扰动值一定非负。
fn jitter(card : Card, seed : Int32) -> Double {
  let lens = card.question.length() + card.answer.length()
  let mixed = seed * 31 + lens * 13 + card.lapses * 3 + card.repetitions
  let m = if mixed < 0 { -(mixed + 1) } else { mixed }
  (m % 100).to_double() / 100.0
}

///|
/// 组卷评分：越贴近目标难度、越可能失分、扰动越靠前的卡片越优先入卷。
fn pick_score(
  card : Card,
  target : Double,
  today : Int32,
  seed : Int32,
) -> Double {
  let h = card_hardness(card)
  let gap = if h > target { h - target } else { target - h }
  risk_score(card, today) * 1.5 - gap + jitter(card, seed) * 0.4
}

///|
/// 卡片去重用的内容键（只看题干与答案，复习状态不参与）。
fn key_of(card : Card) -> String {
  let qlen = card.question.length().to_string()
  let alen = card.answer.length().to_string()
  qlen + "|" + alen + "|" + card.question + "|" + card.answer
}

///|
/// 该卡片是否已经入卷（按内容键判断，避免同一道题出两次）。
fn is_picked(picked : Array[String], card : Card) -> Bool {
  let key = key_of(card)
  let mut found = false
  for p in picked {
    if p == key {
      found = true
    }
  }
  found
}

///|
/// 在标签列表里找标签下标，找不到返回 -1。
fn index_of_tag(tags : Array[String], tag : String) -> Int32 {
  let mut idx = -1
  for i, t in tags {
    if idx < 0 && t == tag {
      idx = i
    }
  }
  idx
}

///|
/// 百分比文本（四舍五入到整数百分比）。
fn percent_text(rate : Double) -> String {
  let p = (rate * 100.0 + 0.5).to_int().to_string()
  p + "%"
}

///|
/// 一张模拟卷：题目、每题分值、总分、限时与题量缺口。
/// `shortfall` 是即使从全卡组兜底补齐后仍然缺的题数（卡组太小或规则太严）。
pub struct ExamPaper {
  questions : Array[Card]
  scores : Array[Int32]
  total_score : Int32
  minutes_per_card : Int32
  duration_minutes : Int32
  shortfall : Int32
}

///|
/// 智能组卷：
/// 1. 逐条规则取候选卡片（已入卷的不再取），按「贴近目标难度 + 风险高」排序，
///    取该规则要求的题量；
/// 2. 某个标签的卡片不够时，从剩余卡片里按风险分从高到低兜底补齐，
///    兜底题按 1 分计，保证卷面题量稳定；
/// 3. 补完仍不够则记入 `shortfall`。
/// 纯逻辑、无 IO；同一种子可复现。
pub fn Deck::build_paper(
  self : Deck,
  spec : PaperSpec,
  today : Int32,
  seed : Int32,
) -> ExamPaper {
  let questions : Array[Card] = []
  let scores : Array[Int32] = []
  let picked : Array[String] = []
  let mut total = 0
  let mut deficit = 0
  for rule in spec.rules {
    let pool : Array[Card] = []
    for card in self.cards {
      let fresh_card = !is_picked(picked, card)
      if fresh_card && has_tag(card, rule.tag) {
        pool.push(card)
      }
    }
    let target = spec.target_difficulty
    let ordered = pool
    ordered.sort_by((a, b) => {
      let sa = pick_score(a, target, today, seed)
      let sb = pick_score(b, target, today, seed)
      sb.compare(sa)
    })
    let mut n = 0
    for card in ordered {
      if n < rule.count {
        questions.push(card)
        scores.push(rule.score)
        picked.push(key_of(card))
        total = total + rule.score
        n = n + 1
      }
    }
    if n < rule.count {
      deficit = deficit + (rule.count - n)
    }
  }
  if deficit > 0 {
    let rest : Array[Card] = []
    for card in self.cards {
      if !is_picked(picked, card) {
        rest.push(card)
      }
    }
    let by_risk = rest
    by_risk.sort_by((a, b) => risk_score(b, today).compare(risk_score(a, today)))
    let mut m = 0
    for card in by_risk {
      if m < deficit {
        questions.push(card)
        scores.push(1)
        picked.push(key_of(card))
        total = total + 1
        m = m + 1
      }
    }
    deficit = deficit - m
  }
  let duration = questions.length() * spec.minutes_per_card
  {
    questions,
    scores,
    total_score: total,
    minutes_per_card: spec.minutes_per_card,
    duration_minutes: duration,
    shortfall: deficit,
  }
}

///|
/// 卷面题数。
pub fn ExamPaper::size(self : ExamPaper) -> Int32 {
  self.questions.length()
}

///|
/// 卷面总分。
pub fn ExamPaper::full_score(self : ExamPaper) -> Int32 {
  self.total_score
}

///|
/// 整卷限时（分钟）。
pub fn ExamPaper::duration(self : ExamPaper) -> Int32 {
  self.duration_minutes
}

///|
/// 开始考试：所有题目置为未作答（-1），计时从 0 开始。
pub fn ExamPaper::start(self : ExamPaper) -> ExamSession {
  let grades : Array[Int32] = []
  for _ in 0..<self.questions.length() {
    grades.push(-1)
  }
  {
    paper: self,
    minutes_per_card: self.minutes_per_card,
    cursor: 0,
    elapsed: 0,
    grades,
    finished: false,
    cached_result: None,
  }
}

///|
/// 限时作答流程状态：当前指针、已用时、每题限时、每题自评分（-1 为未作答）。
pub struct ExamSession {
  paper : ExamPaper
  minutes_per_card : Int32
  mut cursor : Int32
  mut elapsed : Int32
  grades : Array[Int32]
  mut finished : Bool
  mut cached_result : ExamResult?
}

///|
/// 卷子总题数。
pub fn ExamSession::total(self : ExamSession) -> Int32 {
  self.paper.questions.length()
}

///|
/// 已作答题数（跳过的题记 0 分，也算已作答）。
pub fn ExamSession::answered(self : ExamSession) -> Int32 {
  let mut n = 0
  for g in self.grades {
    if g >= 0 {
      n = n + 1
    }
  }
  n
}

///|
/// 未作答题数（只会因为超时而产生）。
pub fn ExamSession::unanswered(self : ExamSession) -> Int32 {
  self.total() - self.answered()
}

///|
/// 当前待作答的题目；答完或超时返回 None。
pub fn ExamSession::current(self : ExamSession) -> Card? {
  if self.is_over() {
    None
  } else {
    Some(self.paper.questions[self.cursor])
  }
}

///|
/// 剩余时间（分钟），不小于 0。
pub fn ExamSession::time_left(self : ExamSession) -> Int32 {
  let left = self.paper.duration_minutes - self.elapsed
  if left < 0 {
    0
  } else {
    left
  }
}

///|
/// 考试是否结束：题做完了，或者用时达到限时。空卷（卡组为空）立即结束。
pub fn ExamSession::is_over(self : ExamSession) -> Bool {
  let done = self.cursor >= self.paper.questions.length()
  let timeout = self.elapsed >= self.paper.duration_minutes
  done || timeout
}

///|
/// 只推进计时不作答（在一题上纠结了很久的场景）。返回是否仍在考试时间内。
pub fn ExamSession::tick(self : ExamSession, minutes : Int32) -> Bool {
  let add = if minutes < 0 { 0 } else { minutes }
  self.elapsed = self.elapsed + add
  !self.is_over()
}

///|
/// 作答当前题：`grade` 为 0-5 自评（超出范围按 sm2.mbt 的口径截断），
/// `minutes` 为该题耗时（<=0 时按每题限时计）。返回是否还有下一题。
/// 考试期间不改动卡片状态，避免「边考边改排期」污染数据。
pub fn ExamSession::answer(
  self : ExamSession,
  grade : Int32,
  minutes : Int32,
) -> Bool {
  if self.is_over() {
    false
  } else {
    let g = if grade < 0 { 0 } else if grade > 5 { 5 } else { grade }
    self.grades[self.cursor] = g
    let used = if minutes <= 0 { self.minutes_per_card } else { minutes }
    self.elapsed = self.elapsed + used
    self.cursor = self.cursor + 1
    !self.is_over()
  }
}

///|
/// 跳过当前题：按 0 分记为已作答并计时。返回是否还有下一题。
pub fn ExamSession::skip(self : ExamSession, minutes : Int32) -> Bool {
  self.answer(0, minutes)
}

///|
/// 某个知识点的失分归因。
pub struct TagLoss {
  tag : String
  asked : Int32
  full : Int32
  earned : Int32
  lost : Int32
  loss_rate : Double
}

///|
/// 考试结果：得分、用时、按知识点的失分归因、失分卡片。
/// `weak_cards` 与 `weak_need` 一一对应；`weak_need` 是该卡在交卷当时还需要
/// 复习的次数，在改写卡片状态之前就算好了。
pub struct ExamResult {
  total_questions : Int32
  answered : Int32
  unanswered : Int32
  full_score : Int32
  earned : Int32
  minutes_used : Int32
  duration : Int32
  overtime : Int32
  passed : Bool
  tag_losses : Array[TagLoss]
  weak_cards : Array[Card]
  weak_need : Array[Int32]
}

///|
/// 交卷：自动评分 + 错题归因，并把得分率低于 60% 的题目（含超时未答）按 SM-2
/// 打进错题本（自评记 1 分，间隔重置为 1 天）。一份卷子只交一次：
/// 重复交卷会重复计遗忘次数。
pub fn ExamSession::finish(self : ExamSession, today : Int32) -> ExamResult {
  // 防重复交卷：第二次调用直接返回首次结果，不重复计遗忘/打错题本
  if self.finished {
    match self.cached_result {
      Some(r) => return r
      None => ()
    }
  }
  let questions = self.paper.questions
  let scores = self.paper.scores
  let tags : Array[String] = []
  let t_full : Array[Int32] = []
  let t_earned : Array[Int32] = []
  let t_asked : Array[Int32] = []
  let weak : Array[Card] = []
  let weak_need : Array[Int32] = []
  let mut full = 0
  let mut earned = 0
  let mut answered_n = 0
  for i, card in questions {
    let q_full = if i < scores.length() { scores[i] } else { 1 }
    full = full + q_full
    let g = if i < self.grades.length() { self.grades[i] } else { -1 }
    // 四舍五入，避免分值 1、评 4 分时整数截断得 0
    let q_earned = if g < 0 { 0 } else { (q_full * g * 2 + 5) / 10 }
    if g >= 0 {
      answered_n = answered_n + 1
    }
    earned = earned + q_earned
    let keys = card_tags(card)
    let keys2 = if keys.length() == 0 { [untagged_label()] } else { keys }
    for k in keys2 {
      let idx = index_of_tag(tags, k)
      if idx < 0 {
        tags.push(k)
        t_full.push(q_full)
        t_earned.push(q_earned)
        t_asked.push(1)
      } else {
        t_full[idx] = t_full[idx] + q_full
        t_earned[idx] = t_earned[idx] + q_earned
        t_asked[idx] = t_asked[idx] + 1
      }
    }
    let rate = if q_full <= 0 { 0 } else { q_earned * 100 / q_full }
    if rate < 60 {
      // 复习量需求在改状态之前算：先在克隆上模拟本次失分（SM-2 记 1 分），
      // 再按 FSRS 排期模拟到掌握标准所需的复习次数
      let probe = exam_clone(card)
      probe.review(1, today)
      weak.push(card)
      weak_need.push(reviews_to_mastery(probe, today))
    }
  }
  let losses : Array[TagLoss] = []
  for i, tag in tags {
    let lost = t_full[i] - t_earned[i]
    let rate = if t_full[i] <= 0 {
      0.0
    } else {
      lost.to_double() / t_full[i].to_double()
    }
    losses.push({
      tag,
      asked: t_asked[i],
      full: t_full[i],
      earned: t_earned[i],
      lost,
      loss_rate: rate,
    })
  }
  let sorted = losses
  sorted.sort_by((a, b) => {
    if a.lost != b.lost {
      b.lost.compare(a.lost)
    } else {
      b.loss_rate.compare(a.loss_rate)
    }
  })
  // 失分题打进错题本：与错题本 / 抽卡 / 学习分析自动打通
  for card in weak {
    card.review(1, today)
  }
  let dur = self.paper.duration_minutes
  let overtime = if self.elapsed > dur { self.elapsed - dur } else { 0 }
  let percent = if full == 0 { 0 } else { earned * 100 / full }
  let result = {
    total_questions: questions.length(),
    answered: answered_n,
    unanswered: questions.length() - answered_n,
    full_score: full,
    earned,
    minutes_used: self.elapsed,
    duration: dur,
    overtime,
    passed: full > 0 && percent >= 60,
    tag_losses: sorted,
    weak_cards: weak,
    weak_need,
  }
  self.finished = true
  self.cached_result = Some(result)
  result
}

///|
/// 得分率（0-1）；总分为 0 时返回 0。
pub fn ExamResult::score_rate(self : ExamResult) -> Double {
  if self.full_score == 0 {
    0.0
  } else {
    self.earned.to_double() / self.full_score.to_double()
  }
}

///|
/// 丢分最多的知识点；没有归因数据时返回空串。
pub fn ExamResult::top_loss_tag(self : ExamResult) -> String {
  if self.tag_losses.length() == 0 {
    ""
  } else {
    self.tag_losses[0].tag
  }
}

///|
/// 指定知识点的失分情况；没有考到该知识点返回 None。
pub fn ExamResult::tag_loss_of(self : ExamResult, tag : String) -> TagLoss? {
  let mut idx = -1
  for i, t in self.tag_losses {
    if idx < 0 && t.tag == tag {
      idx = i
    }
  }
  if idx < 0 {
    None
  } else {
    Some(self.tag_losses[idx])
  }
}

///|
/// 考后归因报告（多行文本）：得分、及格线、用时与超时、失分知识点排行。
pub fn ExamResult::to_text(self : ExamResult) -> String {
  if self.total_questions == 0 {
    return "本次没有组到题目：卡组为空或标签与组卷规则不匹配，先导入卡组或放宽规则。"
  }
  let verdict = if self.passed {
    "达到 60% 及格线"
  } else {
    "未达 60% 及格线"
  }
  let late = if self.overtime > 0 {
    "，超时 " + self.overtime.to_string() + " 分钟"
  } else {
    ""
  }
  let head = "模拟考：" +
    self.earned.to_string() +
    "/" +
    self.full_score.to_string() +
    " 分（得分率 " +
    percent_text(self.score_rate()) +
    "），" +
    verdict +
    "；作答 " +
    self.answered.to_string() +
    "/" +
    self.total_questions.to_string() +
    " 题，用时 " +
    self.minutes_used.to_string() +
    "/" +
    self.duration.to_string() +
    " 分钟" +
    late +
    "\n错题归因（按失分从多到少）："
  let mut out = head
  for i, t in self.tag_losses {
    if i < 5 {
      let line = "\n- " +
        t.tag +
        "：丢 " +
        t.lost.to_string() +
        " 分 / 共 " +
        t.full.to_string() +
        " 分（失分率 " +
        percent_text(t.loss_rate) +
        "，考了 " +
        t.asked.to_string() +
        " 题）"
      out = out + line
    }
  }
  let tail = "\n失分卡片 " +
    self.weak_cards.length().to_string() +
    " 张，已按 SM-2 自动打入错题本（下次复习为明天）。"
  out + tail
}

///|
/// 补救计划里某个知识点的行动项。
pub struct RemedialStep {
  tag : String
  focus_cards : Int32
  required_reviews : Int32
  daily_reviews : Int32
  loss_rate : Double
}

///|
/// 考后补救复习计划：按失分知识点排定优先级，算到考试日前每天要刷多少次。
pub struct RemedialPlan {
  days_left : Int32
  /// 失分卡张数（多标签卡只计一次）。
  focus_cards : Int32
  /// 不限每日量、纯按间隔排期模拟到考试日所需的总复习次数，
  /// 含已掌握卡到期后的保持性复习；与可行性判定同源同模拟。
  required_reviews : Int32
  /// 平均每天至少要复习的次数（总次数 / 剩余天数向上取整）。
  /// 这只是平均量，不构成「来得及」的依据，见 `feasible`。
  daily_load : Int32
  /// 不限量排期下考前窗口内单日复习次数的峰值（到期扎堆的那天要刷多少次）。
  peak_daily_load : Int32
  /// 是否来得及：逐卡逐日模拟核对后，全部失分卡都能在考试日之前
  /// 按 FSRS 复习间隔排完到掌握标准、考试日可提取性 R >= 0.9，
  /// 且每天复习量不超过每日上限时才为 true。平均每日次数不超
  /// 上限但某次复习的到期日排到考试日之后，一律 false。
  feasible : Bool
  /// 不限每日量、纯按复习间隔排期时，考前能排完的失分卡数。
  /// 小于 `focus_cards` 说明卡在间隔本身，提高每日上限也排不完；
  /// 等于 `focus_cards` 但 `feasible` 为 false 说明卡在每日上限。
  completable_cards : Int32
  /// 排完所需的最小每日上限（逐日模拟二分求得并实测验证）。
  /// 间隔本身排不完时为 -1（提高上限无用）；无需复习时为 0。
  needed_daily_limit : Int32
  steps : Array[RemedialStep]
}

///|
priv struct RemedialSim {
  /// 考前排完的卡数：已掌握且考试日 R >= 0.9。
  done : Int32
  /// 模拟中实际发生的复习总次数（含保持性复习）。
  reviews : Int32
  /// 单日复习次数峰值。
  peak : Int32
}

///|
/// 逐日模拟补救排期：克隆失分卡，从今天模拟到考试日（不含考试日
/// 当天，与 `Deck::exam_plan` 同口径）；每天只复习已到期的卡
/// （未掌握优先、到期最早优先、可提取性 R 最低优先），至多
/// `daily_limit` 次，每次调用与真实复习相同的 `Card::review_fsrs`
/// （grade=4 正常答对、目标保持率 0.9），下次到期日由 FSRS 间隔
/// 决定。已掌握卡到期后同样排保持性复习，不会「掌握了就永久
/// 跳过、到考试日早已忘光还算排完」。
/// 排完标准与冲刺计划同口径：`Card::is_mastered` 且考试日
/// R >= 0.9。这样每张卡的每一次复习都落在它真实的到期日上：
/// 间隔排到考试日之后的复习在模拟中根本不会发生，该卡也就
/// 不会被计为排完。
fn remedial_simulate(
  cards : Array[Card],
  today : Int32,
  exam_day : Int32,
  daily_limit : Int32,
) -> RemedialSim {
  let clones : Array[Card] = []
  for c in cards {
    clones.push(exam_clone(c))
  }
  let limit = if daily_limit < 0 { 0 } else { daily_limit }
  // 考试日已过时按今天核对 R，避免负 elapsed 让 R 恒为 1.0
  let exam = if exam_day > today { exam_day } else { today }
  // 模拟窗口封顶 10 年：grade=4 排期下失分卡至多约半年即可掌握，
  // 封顶只防考试日传了天文数字时空转，不影响可行性判定
  //（封顶前排完必然在考试日前排完）。
  let end = today + 3650
  let mut reviews = 0
  let mut peak = 0
  // done 在考试日边界快照：模拟会越过考试日继续排到掌握，
  // 以便 required_reviews 是排完所需的总次数而非考前窗口内
  // 恰好发生的次数；但考后完成的复习不计入排完。
  let mut done_at_exam = -1
  for day in today..<end {
    if day >= exam && done_at_exam < 0 {
      let mut n = 0
      for c in clones {
        if c.is_mastered() && c.retrievability(exam) >= 0.9 {
          n = n + 1
        }
      }
      done_at_exam = n
    }
    // 全部已掌握且下次到期不早于考试日：无需再排，提前结束；
    // 考试日之后全部掌握也结束（不再计考后保持性复习）
    let mut settled = true
    let mut all_mastered = true
    for c in clones {
      if !c.is_mastered() {
        settled = false
        all_mastered = false
      } else if c.due_day < exam {
        settled = false
      }
    }
    if settled || (day >= exam && all_mastered) || limit == 0 {
      break
    }
    let due : Array[Int32] = []
    for i, c in clones {
      if c.due_day <= day {
        due.push(i)
      }
    }
    due.sort_by((a, b) => {
      let ca = clones[a]
      let cb = clones[b]
      if ca.is_mastered() != cb.is_mastered() {
        if ca.is_mastered() {
          1
        } else {
          -1
        }
      } else if ca.due_day != cb.due_day {
        ca.due_day.compare(cb.due_day)
      } else {
        ca.retrievability(day).compare(cb.retrievability(day))
      }
    })
    let mut done_today = 0
    for i in due {
      if done_today < limit {
        clones[i].review_fsrs(4, day, 0.9)
        done_today = done_today + 1
      }
    }
    reviews = reviews + done_today
    if day < exam && done_today > peak {
      peak = done_today
    }
  }
  let done = if done_at_exam >= 0 {
    done_at_exam
  } else {
    // 模拟在考试日之前就已 settled（或上限为 0 未排任何复习）：
    // 状态不再变化，直接按考试日核对
    let mut n = 0
    for c in clones {
      if c.is_mastered() && c.retrievability(exam) >= 0.9 {
        n = n + 1
      }
    }
    n
  }
  { done, reviews, peak, }
}

///|
/// 生成考后补救计划。`daily_limit` 为每天最多能复习的次数
/// （<= 0 表示每天一次都复习不了，不再擅自按 1 次算）。
/// 只处理本次真实丢分的知识点（`lost > 0`），顺序沿用归因排序。
///
/// 可行性判定（回应复审「只比较平均每日次数与上限、没有核对各次
/// 复习的到期日期」）：不再用平均每日量判来得及。改为对全部失分卡
/// 做逐日排期模拟（`remedial_simulate`）：每张卡的每一次复习都必须
/// 落在它按 FSRS 间隔算出的到期日上、且在考试日之前完成到掌握
/// 标准并保持考试日 R >= 0.9，同时每天复习量不超过
/// `daily_limit`，全部满足才 `feasible=true`。只要任一卡的任一次
/// 复习到期日晚于考试日（含考试就在今天、卡片尚未到期），或排队
/// 后超限顺延导致排不完，一律判不来得及，并在文案中区分是卡在
/// 间隔还是卡在每日上限（后者给出所需最小上限）。总复习次数与
/// 各知识点次数都取自同一模拟（含保持性复习），按当前卡片状态
/// 现算，计划晚几天再生成也不会用过期数字；多标签卡在各知识点
/// 步骤里都会出现，但总量按卡去重。
/// 假设声明：模拟复习自评取 grade=4（正常答对），与冲刺计划
/// 同一假设；真实自评更低时间隔增长更慢，实际可能排不完，
/// 这是模型边界，文案中明示。
pub fn ExamResult::remedial_plan(
  self : ExamResult,
  today : Int32,
  exam_day : Int32,
  daily_limit : Int32,
) -> RemedialPlan {
  let days_left = if exam_day > today { exam_day - today } else { 0 }
  let days = if days_left < 1 { 1 } else { days_left }
  let limit = if daily_limit < 0 { 0 } else { daily_limit }
  let focus = self.weak_cards.length()
  // 不限量模拟只看间隔本身排不排得完，并给出总次数与单日峰值；
  // 限量模拟再叠加每日上限。两者都逐卡核对到期日，
  // 平均每日量只作展示、不作判定。
  let full = remedial_simulate(self.weak_cards, today, exam_day, focus)
  let planned = remedial_simulate(self.weak_cards, today, exam_day, limit)
  let steps : Array[RemedialStep] = []
  for t in self.tag_losses {
    if t.lost > 0 {
      let subset : Array[Card] = []
      for card in self.weak_cards {
        if matches_loss_tag(card, t.tag) {
          subset.push(card)
        }
      }
      if subset.length() > 0 {
        let sub = remedial_simulate(subset, today, exam_day, subset.length())
        steps.push({
          tag: t.tag,
          focus_cards: subset.length(),
          required_reviews: sub.reviews,
          daily_reviews: ceil_div(sub.reviews, days),
          loss_rate: t.loss_rate,
        })
      }
    }
  }
  // 所需最小每日上限：间隔排不完则 -1；排得完则二分求最小量
  // 并逐个实测验证（不只靠单调性推断）
  let needed = if full.done < focus {
    -1
  } else if full.reviews == 0 {
    0
  } else {
    let mut lo = 0
    let mut hi = focus
    while lo < hi {
      let mid = (lo + hi) / 2
      if remedial_simulate(self.weak_cards, today, exam_day, mid).done >= focus {
        hi = mid
      } else {
        lo = mid + 1
      }
    }
    let mut n = lo
    while n < focus &&
          remedial_simulate(self.weak_cards, today, exam_day, n).done < focus {
      n = n + 1
    }
    n
  }
  {
    days_left,
    focus_cards: focus,
    required_reviews: full.reviews,
    daily_load: ceil_div(full.reviews, days),
    peak_daily_load: full.peak,
    feasible: planned.done >= focus,
    completable_cards: full.done,
    needed_daily_limit: needed,
    steps,
  }
}

///|
/// 补救计划文本（多行）：总缺口、每天配额、是否来得及、逐知识点行动项。
pub fn RemedialPlan::to_text(self : RemedialPlan) -> String {
  if self.steps.length() == 0 {
    return "本次模拟考没有需要补救的知识点。"
  }
  // 文案与逐卡到期日核对结论一致：只有全部失分卡按间隔排完且
  // 不超每日上限才说来得及；排不完时区分卡在间隔还是卡在上限，
  // 不再出现平均每日量不超上限就说来得及。
  let verdict = if self.feasible {
    "逐卡核对复习到期日，考前按间隔排得完且不超每日上限，来得及（按每次正常答对模拟）"
  } else if self.completable_cards < self.focus_cards {
    "按复习间隔排不完：只有 " +
    self.completable_cards.to_string() +
    "/" +
    self.focus_cards.to_string() +
    " 张失分卡能在考前按间隔复习到掌握标准，其余卡的复习到期日排到了考试日之后，提高每日上限也来不及，需要提前开始或降低考前掌握目标"
  } else {
    "逐卡到期日虽可在考前排完，但每天复习量超过每日上限，需要把每日上限提高到至少 " +
    self.needed_daily_limit.to_string() +
    " 次或提前开始"
  }
  let head = "考后补救：" +
    self.focus_cards.to_string() +
    " 张失分卡需要约 " +
    self.required_reviews.to_string() +
    " 次复习，剩 " +
    self.days_left.to_string() +
    " 天则每天至少 " +
    self.daily_load.to_string() +
    " 次，" +
    verdict
  let mut out = head
  for s in self.steps {
    let line = "\n- 先补 " +
      s.tag +
      "：重点 " +
      s.focus_cards.to_string() +
      " 张卡，约 " +
      s.required_reviews.to_string() +
      " 次复习（每天 " +
      s.daily_reviews.to_string() +
      " 次），该知识点失分率 " +
      percent_text(s.loss_rate)
    out = out + line
  }
  out
}
