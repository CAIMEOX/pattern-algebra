///|
using @immut/hashmap {singleton, new as empty}

///|
pub fn Pattern::fv_even(self : Pattern) -> Set[Var] {
  let set = Set::new()
  fn go(p : Pattern) {
    match p {
      PVar(v) => set.add(v)
      PCtor(_, ps) => ps.each(go)
      PTop | PBottom => ()
      PAnd(p1, p2) | POr(p1, p2) => {
        go(p1)
        go(p2)
      }
      PNot(p) => p.fv_odd().each(set.add(_))
    }
  }

  go(self)
  set
}

///|
pub fn Pattern::fv_odd(self : Pattern) -> Set[Var] {
  let set = Set::new()
  fn go(p : Pattern) {
    match p {
      PCtor(_, ps) => ps.each(go)
      PVar(_) | PTop | PBottom => ()
      PAnd(p1, p2) | POr(p1, p2) => {
        go(p1)
        go(p2)
      }
      PNot(p) => p.fv_even().each(set.add(_))
    }
  }

  go(self)
  set
}

///|
pub fn Pattern::matches(self : Pattern, v : Value) -> Subst raise Match {
  match self {
    PVar(x) => (singleton(x, v) : Subst)
    PTop => empty()
    PNot(p) => p.not_matches(v)
    PAnd(p1, p2) => p1.matches(v).0.union(p2.matches(v).0)
    POr(p1, p2) => p1.matches(v) catch { Match => p2.matches(v) }
    PCtor(name, ps) => {
      guard v is VApp(name2, vs) && name == name2 else { raise Match }
      let pvs = ps.zip(vs)
      let mut acc = empty()
      let mut n = pvs.length()
      while n > 0 {
        let (p, v) = pvs[n - 1]
        acc = acc.union(p.matches(v).0)
        n = n - 1
      }
      acc
    }
    PBottom => raise Match
  }
}

///|
pub fn Pattern::not_matches(self : Pattern, v : Value) -> Subst raise Match {
  match self {
    PBottom => empty()
    PNot(p) => p.matches(v)
    PCtor(name, ps) => {
      guard v is VApp(name2, vs) && name == name2 else { empty() }
      let pvs = ps
        .zip(vs)
        .map(fn(pv) { Ok(pv.0.not_matches(pv.1)) catch { Match => Err(Match) } })
      match
        pvs.search_by(fn(r) {
          match r {
            Ok(_) => true
            Err(_) => false
          }
        }) {
        Some(idx) =>
          match pvs[idx] {
            Ok(subst) => subst
            Err(_) => raise Match
          }
        None => raise Match
      }
    }
    PAnd(p1, p2) => p1.not_matches(v) catch { Match => p2.not_matches(v) }
    POr(p1, p2) => p1.not_matches(v).0.union(p2.not_matches(v).0)
    PTop | PVar(_) => raise Match
  }
}

///|
pub fn Pattern::linP(self : Pattern) -> Bool {
  match self {
    PBottom | PTop | PVar(_) => true
    POr(p1, p2) => p1.linP() && p2.linP() && p1.fv_even() == p2.fv_even()
    PAnd(p1, p2) =>
      p1.linP() &&
      p2.linP() &&
      p1.fv_even().intersection(p2.fv_even()).is_empty()
    PNot(p) => p.linN()
    PCtor(_, ps) =>
      ps.iter().all(fn(p) { p.linP() }) &&
      ps
      .fold(init=Set::new(), fn(acc, pat) { acc.intersection(pat.fv_even()) })
      .is_empty()
  }
}

///|
pub fn Pattern::linN(self : Pattern) -> Bool {
  match self {
    PBottom | PTop | PVar(_) => true
    POr(p1, p2) =>
      p1.linN() && p2.linN() && p1.fv_odd().intersection(p2.fv_odd()).is_empty()
    PAnd(p1, p2) => p1.linN() && p2.linN() && p1.fv_odd() == p2.fv_odd()
    PNot(p) => p.linP()
    PCtor(_, ps) =>
      ps.iter().all(fn(p) { p.linN() }) &&
      ps.map(fn(p) { p.fv_odd() }).iter().all(Set::is_empty)
  }
}

///|
pub fn Pattern::det(self : Pattern) -> Bool {
  match self {
    PTop | PBottom | PVar(_) => true
    PAnd(p1, p2) =>
      (p1.det() && p2.det()) &&
      (
        not(PNot(p1).overlap(PNot(p2))) ||
        (p1.fv_odd().is_empty() && p2.fv_odd().is_empty())
      )
    POr(p1, p2) =>
      (p1.det() && p2.det()) &&
      (
        not(p1.overlap(p2)) ||
        (p1.fv_even().is_empty() && p2.fv_even().is_empty())
      )
    PNot(p) => p.det()
    PCtor(_, ps) => ps.iter().all(fn(p) { p.det() })
  }
}

///|
pub fn Pattern::overlap(self : Pattern, _other : Pattern) -> Bool {
  abort("overlap: not implemented")
}

///|
pub fn Pattern::op_get(self : Pattern, val : Expression) -> Clause {
  { pattern: self, expr: val }
}

///|
impl Show for Pattern with to_string(self) {
  match self {
    PVar(v) => v.0
    PTop => "_"
    PBottom => "#"
    PAnd(p1, p2) => "\{p1} & \{p2}"
    POr(p1, p2) => "\{p1} || \{p2}"
    PNot(p) => "¬(\{p})"
    PCtor(cn, _ps) if cn.arity == 0 => cn.name
    PCtor(cn, ps) => cn.name + "(" + ps.map(Show::to_string(_)).join(", ") + ")"
  }
}

///|
impl Show for Pattern with output(self, logger) {
  logger.write_string(self.to_string())
}
