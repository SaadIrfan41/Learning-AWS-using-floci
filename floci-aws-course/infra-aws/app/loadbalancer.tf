# The front door: an Application Load Balancer in the two public subnets.
# The app's web page calls its API at /api on the same address, so one rule sends /api/* to the
# backend server and everything else goes to the frontend server.

resource "aws_lb" "main" {
  name               = "${var.name}-alb"
  load_balancer_type = "application"
  internal           = false
  subnets            = local.public_subnet_ids
  security_groups    = [aws_security_group.alb.id]
}

locals {
  targets = {
    frontend = { port = 80, health_path = "/healthz", instance_id = aws_instance.frontend.id }
    backend  = { port = 8000, health_path = "/api/health", instance_id = aws_instance.backend.id }
  }
}

# One target group per tier, with a health check: only healthy servers get traffic.
resource "aws_lb_target_group" "app" {
  for_each = local.targets

  name        = "${var.name}-${each.key}"
  vpc_id      = aws_vpc.main.id
  target_type = "instance"
  protocol    = "HTTP"
  port        = each.value.port

  health_check {
    path                = each.value.health_path
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_target_group_attachment" "app" {
  for_each = local.targets

  target_group_arn = aws_lb_target_group.app[each.key].arn
  target_id        = each.value.instance_id
  port             = each.value.port
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  # Anything no rule matches goes to the frontend.
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app["frontend"].arn
  }
}

resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app["backend"].arn
  }
}
