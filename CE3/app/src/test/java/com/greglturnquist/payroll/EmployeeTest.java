package com.greglturnquist.payroll;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class EmployeeTest {

    @Test
    void testConstructorAndGetters() {
        Employee e = new Employee("Frodo", "Baggins", "ring bearer");
        assertEquals("Frodo", e.getFirstName());
        assertEquals("Baggins", e.getLastName());
        assertEquals("ring bearer", e.getDescription());
    }

    @Test
    void testSetters() {
        Employee e = new Employee("Frodo", "Baggins", "ring bearer");
        e.setFirstName("Bilbo");
        e.setLastName("Took");
        e.setDescription("burglar");
        e.setId(1L);
        assertEquals("Bilbo", e.getFirstName());
        assertEquals("Took", e.getLastName());
        assertEquals("burglar", e.getDescription());
        assertEquals(1L, e.getId());
    }

    @Test
    void testEqualsAndHashCode() {
        Employee e1 = new Employee("Frodo", "Baggins", "ring bearer");
        Employee e2 = new Employee("Frodo", "Baggins", "ring bearer");
        assertEquals(e1, e1);
        assertNotEquals(e1, null);
        assertNotEquals(e1, "some string");
        assertEquals(e1.hashCode(), e2.hashCode());
    }

    @Test
    void testToString() {
        Employee e = new Employee("Frodo", "Baggins", "ring bearer");
        String result = e.toString();
        assertTrue(result.contains("Frodo"));
        assertTrue(result.contains("Baggins"));
        assertTrue(result.contains("ring bearer"));
    }

    @Test
    void testDefaultConstructor() {
        Employee e = new Employee("Sam", "Gamgee", "gardener");
        assertNotNull(e);
    }
}
