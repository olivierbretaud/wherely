package app.wherely.core;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;

/** Essai de la CI (WHR-126), à ne pas fusionner. */
@RestController
class TrialController {

    record TrialDto(String id) {}

    @GetMapping("/api/trials/{id}")
    TrialDto get(@PathVariable String id) {
        return new TrialDto(id);
    }
}
