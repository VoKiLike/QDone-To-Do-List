enum TaskFormField {
  date('дату'),
  time('время'),
  priority('приоритет'),
  repeat('повтор'),
  reminder('напоминание');

  const TaskFormField(this.label);
  final String label;
}
