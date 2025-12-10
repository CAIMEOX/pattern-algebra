///|
pub fn Expression::apply_subst(self : Expression, subst : Subst) -> Expression {
  match self {
    Var(v) =>
      match subst.0.get(v) {
        Some(v) => v.to_expr()
        None => Var(v)
      }
    Ctor(name, exp) => Ctor(name, exp.map(fn(e) { e.apply_subst(subst) }))
    Default => Default
    Case(e, clauses~, default~) => {
      let clauses = clauses.map(fn(c) {
        { pattern: c.pattern, expr: c.expr.apply_subst(subst) }
      })
      Case(e.apply_subst(subst), clauses~, default=default.apply_subst(subst))
    }
  }
}

///|
fn Value::to_expr(self : Value) -> Expression {
  guard self is VApp(name, vs)
  Ctor(name, vs.map(fn(v) { v.to_expr() }))
}

///|
pub fn Expression::step(self : Expression) -> Result[Expression, Value] raise {
  match self {
    Var(_) | Default => raise Step
    Ctor(cn, vs) => Err(VApp(cn, vs.map(fn(v) { v.steps() })))
    Case(e, clauses~, default~) => {
      let v = e.steps()
      for clause in clauses {
        let pattern = clause.pattern
        let expr = clause.expr
        try {
          let subst = pattern.matches(v)
          let new_expr = expr.apply_subst(subst)
          break Ok(new_expr)
        } catch {
          Match => ()
        }
      } else {
        if clauses
          .iter()
          .map(fn(c) {
            try {
              let _ = c.pattern.not_matches(v)
              true
            } catch {
              Match => false
            }
          })
          .all(fn(x) { x }) {
          Ok(default)
        } else {
          raise Step // non-exhaustive pattern match
        }
      }
    }
  }
}

///|
pub fn Expression::steps(self : Expression) -> Value raise {
  loop self.step() {
    Ok(e) => continue e.step()
    Err(v) => v
  }
}

///|
pub fn Pattern::nnfP(self : Pattern) -> Pattern {
  match self {
    PAnd(p1, p2) => PAnd(p1.nnfP(), p2.nnfP())
    POr(p1, p2) => POr(p1.nnfP(), p2.nnfP())
    PNot(p) => p.nnfN()
    PCtor(cn, vs) => PCtor(cn, vs.map(fn(p) { p.nnfP() }))
    PTop | PBottom | PVar(_) => self
  }
}

///|
pub fn Pattern::nnfN(self : Pattern) -> Pattern {
  match self {
    PAnd(p1, p2) => POr(p1.nnfN(), p2.nnfN())
    POr(p1, p2) => PAnd(p1.nnfN(), p2.nnfN())
    PNot(p) => p.nnfP()
    PCtor(cn, vs) => {
      let l = vs.length()
      let val = Array::make(l, PTop)
      guard l > 0 else { PNot(PCtor(cn, [])) }
      vs
      .mapi(fn(i, p) {
        let pa = val.copy()
        pa[i] = p.nnfN()
        PCtor(cn, pa)
      })
      .fold(init=PCtor(cn, val), fn(acc, p) { POr(acc, p) })
    }
    PTop => PBottom
    PBottom => PTop
    PVar(x) => PNot(PVar(x))
  }
}

///|
pub fn Pattern::dnf(self : Pattern) -> Set[Pattern] {
  match self {
    PVar(_) | PNot(PVar(_)) | PTop | PBottom => Set::from_array([self])
    PNot(PCtor(_, vs)) if vs.iter().all(fn(p) { p == PTop }) =>
      Set::from_array([self])
    PCtor(cn, vs) =>
      cartesian(vs.map(fn(p) { p.dnf() }).map(Set::iter)).map(fn(c) {
        PCtor(cn, Iter::collect(c))
      })
      |> Set::from_iter
    PAnd(p1, p2) =>
      cartesian([p1.dnf().iter(), p2.dnf().iter()]).map(fn(c) {
        guard c.collect() is [x, y]
        PAnd(x, y)
      })
      |> Set::from_iter
    POr(p1, p2) => p1.dnf().union(p2.dnf())
    PNot(_) => abort("dnf: unexpected pattern, not in NNF")
  }
}

///|
test {
  let sat = CtorName::{ name: "sat", arity: 0 } |> PCtor([])
  let sun = CtorName::{ name: "sun", arity: 0 } |> PCtor([])
  let p1 = PAnd(PVar("x"), PNot(POr(sat, sun)))
  let p2 = PAnd(PVar("x"), POr(sat, sun))
  inspect(p1, content="x & ¬(sat || sun)")
  inspect(p1.nnfP(), content="x & ¬(sat) & ¬(sun)")
  inspect(p2, content="x & sat || sun")
  inspect(p2.nnfP(), content="x & sat || sun")
  inspect(p1.nnfP().dnf(), content="{x & ¬(sat) & ¬(sun)}")
  inspect(p2.nnfP().dnf(), content="{x & sat, x & sun}")
}

///|
test {
  let true_ = CtorName::{ name: "true", arity: 0 }
  let b_true = true_ |> Ctor(_, [])
  let false_ = CtorName::{ name: "false", arity: 0 }
  let b_false = false_ |> Ctor(_, [])
  let cons_ = CtorName::{ name: "cons", arity: 2 }
  let cons = fn(x, xs) { cons_ |> Ctor(_, [x, xs]) }
  let nil_ = CtorName::{ name: "nil", arity: 0 }
  let nil = nil_ |> Ctor(_, [])
  let lst = cons(b_true, nil)
  let cases = Case(
    lst,
    clauses=[PCtor(nil_, [])[b_false], PNot(PCtor(nil_, []))[b_true]],
    default=b_false,
  )
  inspect(cases.steps(), content="VApp(true, [])")
  let cases = Case(
    b_true,
    clauses=[PCtor(false_, [])[b_true], PNot(PNot(PCtor(true_, [])))[b_false]],
    default=b_false,
  )
  inspect(cases.steps(), content="VApp(false, [])")
}
