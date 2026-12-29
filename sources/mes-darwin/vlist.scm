;; Mes needs only NYACC's persistent maps. Most keys are macro names.
;; Share the tail on insertion and visit the oldest definitions first.
(define-module (ice-9 vlist)
  #:export (vlist-null vlist? alist->vhash vhash-cons vhash-assoc vhash-fold-right))

(define vlist-null '())
(define vlist? list?)
(define (alist->vhash pairs) pairs)
(define vhash-cons acons)
(define vhash-assoc assoc)
(define (vhash-fold-right proc init table)
  (if (null? table)
      init
      (proc (caar table) (cdar table)
            (vhash-fold-right proc init (cdr table)))))
